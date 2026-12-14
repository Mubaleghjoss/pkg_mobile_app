import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/providers.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/session_store.dart';
import '../auth/application/auth_controller.dart';

const categories = {
  'chat': 'Pesan', 'task': 'Tugas', 'submission': 'Pengumpulan',
  'verification': 'Verifikasi', 'attendance': 'Presensi', 'reminder': 'Pengingat',
  'announcement': 'Pengumuman', 'material': 'Materi', 'achievement': 'Pencapaian',
};

typedef NoticeTarget = ({String type, int id});

NoticeTarget? _parseTarget(Object? value) {
  if (value case {'type': String type, 'id': int id} when id > 0) {
    return (type: type, id: id);
  }
  return null;
}

class Notice {
  Notice(Map row)
      : id = row['id'] as int,
        title = row['title'] as String,
        body = row['body'] as String,
        category = row['category'] as String,
        target = _parseTarget(row['target']),
        thread = row['category'] == 'chat' && RegExp(r'^(pamong|siswa|group):[1-9][0-9]{0,18}$').hasMatch('${row['thread_key']}')
            ? row['thread_key'] as String : null,
        date = DateTime.parse(row['created_at'] as String).toLocal(),
        important = row['category'] == 'announcement' && row['important'] == true,
        unread = row['read_at'] == null;
  final int id;
  final NoticeTarget? target;
  final String? thread;
  final String title, body, category;
  final DateTime date;
  final bool unread, important;
}

class NotificationUnavailable implements Exception {}

class NotificationApi {
  NotificationApi(this.dio, this.store, this.session);
  final Dio dio;
  final SessionStore store;
  final AuthSession session;
  final cancel = CancelToken();

  SessionSnapshot? _bound;

  bool _matches(SessionSnapshot? snapshot) => !cancel.isCancelled && !session.isExpired &&
      identical(snapshot?.session, session) && (_bound?.isSameSession(snapshot) ?? true);

  Future<bool> current() async => _matches(await store.readSnapshot());

  Future<Map> request(String suffix, {String method = 'GET', Map<String, dynamic>? query, Map? data}) =>
      _send('/notifications$suffix', method: method, query: query, data: data);

  Future<Map> groupMessages(int id, int page) {
    if (session.actor == AuthActor.ortu || id <= 0 || page < 1 || page > 1000000) {
      throw NotificationUnavailable();
    }
    return _send('/mobile/chat/groups/$id/messages', query: {'page': page, 'per_page': 30});
  }

  Future<Map> _send(String path, {String method = 'GET', Map<String, dynamic>? query, Map? data}) async {
    final snapshot = await store.readSnapshot();
    if (snapshot == null || !_matches(snapshot)) throw StateError('Sesi berubah');
    _bound ??= snapshot;
    final response = await dio.request<dynamic>(path,
      options: ApiClientFactory.requireSession(snapshot).copyWith(method: method, followRedirects: false),
      queryParameters: query, data: data, cancelToken: cancel);
    if (!await current()) throw StateError('Sesi berubah');
    if (const [404, 405, 503].contains(response.statusCode)) throw NotificationUnavailable();
    if (response.statusCode != 200 || response.data is! Map) throw const FormatException();
    return response.data as Map;
  }
}

final notificationApiProvider = Provider<NotificationApi?>((ref) {
  final session = ref.watch(authControllerProvider.select((a) => a.isAuthenticated ? a.session : null));
  if (session == null || session.isExpired) return null;
  final api = NotificationApi(ref.watch(dioProvider), ref.watch(sessionStoreProvider), session);
  ref.onDispose(() => api.cancel.cancel());
  return api;
});

final notificationCenterProvider = ChangeNotifierProvider<NotificationCenter>((ref) {
  final center = NotificationCenter(ref.watch(notificationApiProvider));
  center.refresh();
  return center;
});

final notificationPreferencesProvider = FutureProvider.autoDispose<Map>((ref) async {
  final api = ref.watch(notificationApiProvider);
  if (api == null) return const {};
  return (await api.request('/preferences'))['data'] as Map;
}, retry: (_, _) => null);

class NotificationCenter extends ChangeNotifier {
  NotificationCenter(this.api);
  final NotificationApi? api;
  int _generation = 0, _page = 0, count = 0;
  bool unread = false, loading = false, more = false, unavailable = false;
  String? category, error;
  bool important = false, _writing = false;
  String search = '';
  List<Notice> rows = [];
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }

  Future<void> filter(bool onlyUnread, String? key, {bool importantOnly = false, String query = ''}) {
    if (_disposed) return Future.value();
    important = importantOnly;
    search = query.trim();
    category = key;
    unread = onlyUnread;
    rows = [];
    more = false;
    return refresh();
  }

  Future<Map> _fetch(int page) => api!.request('', query: {
    'page': page, 'per_page': 20,
    if (unread) 'unread': 1,
    if (important) 'important': 1,
    if (search.isNotEmpty) 'q': search,
    if (category != null) 'category': category,
  });

  Future<void> refresh({bool append = false}) async {
    if (_disposed || api == null || (append && (loading || !more))) return;
    final generation = ++_generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = append ? _page + 1 : 1;
      final result = await _fetch(page);
      if (generation != _generation) return;
      final meta = result['meta'] as Map;
      final merged = {if (append) for (final row in rows) row.id: row};
      for (final data in result['data'] as List) {
        final row = Notice(data as Map);
        if (row.id > 0) merged[row.id] = row;
      }
      more = page < (meta['last_page'] as int);
      count = meta['unread_count'] as int;
      rows = merged.values.toList();
      unavailable = false;
      _page = page;
    } catch (e) {
      if (generation != _generation) return;
      if (e is NotificationUnavailable) unavailable = true;
      error = unavailable ? 'Notifikasi belum tersedia di server.' : 'Gagal memperbarui. Periksa koneksi Anda.';
    } finally {
      if (generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> mutate({int? id, bool delete = false}) async {
    if (_disposed || _writing || api == null || (delete && id == null) || (id != null && id <= 0)) return false;
    _writing = true;
    try {
      final result = await api!.request(delete ? '/$id' : id == null ? '/read-all' : '/$id/read',
          method: delete ? 'DELETE' : 'POST');
      if (_disposed) return false;
      if (delete) {
        if (result['data'] is! Map || result['data']['deleted'] != true) return false;
        // Never restore a confirmed deletion if the follow-up GET fails.
        if (rows.any((n) => n.id == id && n.unread) && count > 0) count--;
        rows = rows.where((n) => n.id != id).toList();
      }
      more = false; // Offsets can shift after a write; restart pagination.
      await refresh();
      return !_disposed;
    } catch (_) {
      return false;
    } finally {
      _writing = false;
    }
  }

  // Push is not authorization. Only use a fresh authenticated server row.
  // Missing detail endpoint (legacy server) is indistinguishable from a
  // revoked notice. Never substitute a cached/list row, even for read items.
  Future<Notice?> resolve(int id) async {
    if (_disposed || api == null || id <= 0) return null;
    try {
      final row = (await api!.request('/$id'))['data'];
      if (!_disposed && row is Map && row['id'] == id) return Notice(row);
    } catch (_) { /* A stale or offline tap cannot open a destination. */ }
    return null;
  }

  int _tap = 0;

  /// Latest tap wins across local, FCM and inbox. A null result means the
  /// caller must not navigate at all, including to the fallback inbox.
  Future<({Notice? notice})?> open(int? id) async {
    final client = api;
    if (_disposed || client == null) return null;
    final serial = ++_tap;
    bool active() => !_disposed && serial == _tap;
    try {
      var notice = id == null ? null : await resolve(id);
      if (!active()) return null;
      if (notice != null && notice.unread) {
        try {
          await client.request('/${notice.id}/read', method: 'POST');
        } catch (_) {
          notice = null;
        }
      }
      if (!active() || !await client.current() || !active()) return null;
      if (notice == null || notice.unread) unawaited(refresh());
      return (notice: notice);
    } catch (_) {
      return null;
    }
  }
}
