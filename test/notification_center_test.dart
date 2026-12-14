import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/notification_focus.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';

class _Api extends Fake implements NotificationApi {
  final calls = <String>[];
  final queries = <Map?>[];
  late Future<Map> Function() response;
  bool valid = true;

  @override
  Future<bool> current() async => valid;

  @override
  Future<Map> request(String suffix, {String method = 'GET', Map<String, dynamic>? query, Map? data}) {
    calls.add('$method $suffix');
    queries.add(query);
    return response();
  }
}

Map page(List<int> ids) => {
  'meta': {'last_page': 2, 'unread_count': 17},
  'data': [for (final id in ids) {
    'id': id, 'category': 'chat', 'title': 'Baru', 'body': 'Buka',
    'route': '/chat', 'created_at': '2026-10-11T09:00:00+07:00',
  }],
};

AuthState auth(AuthActor actor) => AuthState(status: AuthStatus.authenticated,
  session: AuthSession(token: 'fake', actor: actor, username: 'u', role: null,
    permissions: const [], expiresAt: null));

void main() {
  test('untrusted tap accepts only one positive decimal inbox key', () {
    expect(notificationId('/notifications/101'), 101);
    for (final path in ['/notifications/0', '/notifications/+2', '/notifications/01',
        '/notifications/1?route=/chat', '//notifications/1', '/tasks', '/notifications/9999999999999999999']) {
      expect(notificationId(path), isNull);
    }
  });

  test('legacy hints cannot revive missing, malformed or revoked targets', () {
    final data = page([7])['data'].first as Map;
    for (final target in [null, 'task', {'type': 'task', 'id': '2'}, {'type': 'task', 'id': 0},
        {'type': 'task', 'id': 2.0}, {'type': '/admin', 'id': 1}]) {
      final notice = Notice({...data, 'announcement_id': 42, 'thread_key': 'pamong:22', 'target': target});
      expect(notificationTarget(notice.target, auth(AuthActor.siswa)), '/notifications');
    }
  });

  test('closed role matrix distinguishes checklist, character and peer IDs', () {
    String to(String type, AuthActor actor) => notificationTarget((type: type, id: 12), auth(actor));
    const staff = AuthActor.staff, parent = AuthActor.ortu, student = AuthActor.siswa;
    expect(to('task', staff), '/kalender?focus=task&focusId=12');
    expect(to('task', student), '/tugas?focus=task&focusId=12');
    expect(to('submission', staff), '/verifikasi?focus=submission&focusId=12');
    expect(to('submission', parent), '/tugas/riwayat?focus=submission&focusId=12');
    expect(to('submission', student), '/notifications');
    expect(to('verification', student), '/tugas/riwayat?focus=verification&focusId=12');
    expect(to('verification', staff), '/notifications');
    expect(to('attendance_schedule', student), startsWith('/presensi-wajah?'));
    expect(to('attendance_record', parent), '/monitoring?focus=attendance_record&focusId=12');
    expect(to('attendance_record', student), '/notifications');
    expect(to('teaching_period', staff), startsWith('/kalender?'));
    expect(to('material', parent), startsWith('/materi/12?'));
    expect(to('rpp', staff), startsWith('/materi/12?'));
    expect(to('rpp', parent), '/notifications');
    expect(to('achievement', parent), startsWith('/pencapaian/pkg?'));
    expect(to('streak', student), startsWith('/poin?'));
    expect(to('announcement', student), '/announcements/12');
    expect(to('chat_pamong', student), '/chat?thread=pamong%3A12');
    expect(to('chat_siswa', staff), '/chat?thread=siswa%3A12');
    expect(to('chat_siswa', student), '/notifications');
    expect(to('chat_group', staff), '/chat/group/12');
    expect(to('chat_group', parent), '/notifications');
  });

  test('unread detail first, mark only that row, no first-page lookup', () async {
    final api = _Api();
    final center = NotificationCenter(api);
    api.response = () async => api.calls.length == 1
        ? {'data': page([301])['data'].first} : page([]);
    expect((await center.open(301))?.notice?.id, 301);
    expect(api.calls, ['GET /301', 'POST /301/read', 'GET ']);
  });

  test('superseded tap and session replacement discard in-flight detail', () async {
    final slow = Completer<Map>();
    final api = _Api()..response = () => slow.future;
    final center = NotificationCenter(api);
    final first = center.open(1);
    api.response = () async => {'data': {...page([2])['data'].first as Map, 'read_at': 'today'}};
    expect((await center.open(2))?.notice?.id, 2);
    slow.complete({'data': page([1])['data'].first});
    expect(await first, isNull);
    api.valid = false;
    expect(await center.open(2), isNull);
    expect(api.calls, ['GET /1', 'GET /2', 'GET /2']);
  });

  test('filtered paging dedupes, keeps global count and fails closed offline', () async {
    final api = _Api()..response = () async => page([5, 4]);
    final center = NotificationCenter(api);
    await center.filter(true, 'chat');
    api.response = () async => page([4, 3]);
    await center.refresh(append: true);
    expect(api.queries.last, {'page': 2, 'per_page': 20, 'unread': 1, 'category': 'chat'});
    expect(center.rows.map((n) => n.id), [5, 4, 3]);
    expect(center.count, 17);
    api.response = () async => {'data': page([3])['data'].first};
    expect(await center.resolve(5), isNull);
    expect((await center.resolve(3))?.id, 3);
    api.response = () async => throw NotificationUnavailable();
    await center.refresh();
    expect(center.unavailable, isTrue);
    expect(center.rows, hasLength(3));
    expect(await center.resolve(3), isNull);
  });

  test('slow response cannot overwrite new filter, mutations re-fetch page one', () async {
    final delayed = Completer<Map>();
    final api = _Api()..response = () => delayed.future;
    final center = NotificationCenter(api);
    final old = center.refresh();
    api.response = () async => page([1]);
    await center.filter(false, 'chat');
    delayed.complete(page([2]));
    await old;
    expect(center.rows.single.id, 1);
    await center.mutate(id: 1);
    await center.mutate();
    api.response = () async {
      if (api.calls.last == 'DELETE /1') return {'data': {'deleted': true}};
      return page([]);
    };
    expect(await center.mutate(id: 1, delete: true), isTrue);
    expect(center.rows, isEmpty);
    expect(api.calls.skip(2), ['POST /1/read', 'GET ', 'POST /read-all', 'GET ', 'DELETE /1', 'GET ']);
    expect(api.queries.last?['page'], 1);
  });
}
