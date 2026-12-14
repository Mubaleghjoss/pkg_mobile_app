import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../notifications/notification_center.dart';

final announcementRepositoryProvider = Provider((ref) {
  final api = ref.watch(notificationApiProvider);
  return api == null ? null : AnnouncementRepository(api);
});

Uri? announcementLink(String value) {
  if (!RegExp(r'^https://[a-z0-9.-]+(?:[/?#][^\s\\]*)?$', caseSensitive: false).hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  return uri != null && uri.host.isNotEmpty && !uri.hasPort && uri.userInfo.isEmpty ? uri : null;
}

class AnnouncementFailure implements Exception {
  const AnnouncementFailure(this.message);
  final String message;
}

class AnnouncementRepository {
  AnnouncementRepository(this._api);
  final NotificationApi _api;
  String _base(bool admin) => admin ? '/admin/announcements' : '/announcements';

  // Share cancellation and session identity, not NotificationApi.request's prefix.
  Future<dynamic> _send(String path, {Map<String, dynamic>? query, Object? post, bool bytes = false}) async {
    final snapshot = await _api.store.readSnapshot();
    if (snapshot == null || !identical(snapshot.session, _api.session) ||
        _api.session.isExpired || _api.cancel.isCancelled) {
      throw const AnnouncementFailure('Sesi berubah. Silakan masuk kembali.');
    }
    final response = await _api.dio.request<dynamic>(path,
      queryParameters: query, data: post, cancelToken: _api.cancel,
      options: ApiClientFactory.requireSession(snapshot).copyWith(
        method: post == null ? 'GET' : 'POST', followRedirects: false,
        responseType: bytes ? ResponseType.bytes : ResponseType.json,
      ),
    );
    if (!await _api.current()) throw const AnnouncementFailure('Sesi berubah.');
    if (response.statusCode != 200) {
      throw AnnouncementFailure(switch (response.statusCode) {
        401 => 'Sesi berakhir.',
        403 => 'Anda tidak memiliki akses.',
        404 => 'Pengumuman atau berkas tidak tersedia atau sudah kedaluwarsa.',
        409 => 'Bukan draf lagi. Muat ulang pengumuman.',
        413 => 'Lampiran terlalu besar untuk server.',
        422 => 'Periksa isian, penerima, berkas, dan waktu WIB.',
        429 => 'Terlalu banyak permintaan. Coba lagi nanti.',
        503 => 'Layanan pengumuman belum tersedia.',
        _ => 'Permintaan pengumuman gagal.',
      });
    }
    return response.data;
  }

  Future<Map> page(int page, {bool admin = false, bool unread = false}) async =>
      await _send(_base(admin), query: {'page': page, if (!admin && unread) 'unread': 1}) as Map;

  Future<Map> _data(String path, [Object? post]) async =>
      (await _send(path, post: post) as Map)['data'] as Map;

  Future<Map> detail(int id, {bool admin = false}) async {
    final item = await _data('${_base(admin)}/$id');
    if (item['id'] != id || id <= 0) throw const FormatException();
    return item;
  }

  Future<void> read([int? id]) async {
    await _data(id == null ? '/announcements/read-all' : '/announcements/$id/read', {});
  }

  Future<Map> preview(Map audience) => _data('/admin/announcements/preview', {'audience': audience});
  Future<Map> stats(int id) => _data('/admin/announcements/$id/stats');
  Future<Map> publish(int id, {String? start, String? end}) =>
      _data('/admin/announcements/$id/publish', {
        'publish_at': ?start,
        'expires_at': ?end,
      });

  Future<Map> save(int? id, Map<String, dynamic> fields, Map<String, MultipartFile> files) {
    final path = id == null ? _base(true) : '${_base(true)}/$id';
    if (files.isEmpty) return _data(path, fields);
    final form = FormData.fromMap(fields);
    for (final file in files.entries) {
      form.files.add(MapEntry(file.key, file.value.clone()));
    }
    return _data(path, form);
  }

  Future<Uint8List> attachment(int id, {required bool admin, required bool pdf}) async {
    final kind = pdf ? 'pdf' : 'image';
    final data = await _send('${_base(admin)}/$id/files/$kind', bytes: true) as Uint8List;
    if (data.isEmpty || data.length > (pdf ? 10 : 4) * 1024 * 1024 ||
        (pdf && String.fromCharCodes(data.take(5)) != '%PDF-')) {
      throw const AnnouncementFailure('Berkas tidak valid.');
    }
    return data;
  }
}
