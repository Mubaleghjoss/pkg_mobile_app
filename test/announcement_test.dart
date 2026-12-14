import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/announcements/announcement_repository.dart';
import 'package:pkgenerus_app/features/announcements/announcement_screen.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';

void main() {
  const session = AuthSession(token: 'test', expiresAt: null, username: 'a', role: 'admin', permissions: []);
  late NotificationApi api;
  late AnnouncementRepository repo;
  final requests = <RequestOptions>[];
  final draft = {'id': 8, 'title': 'Pertemuan', 'body': 'Sabtu pagi', 'state': 'draft', 'audience': {'type': 'all'}};

  Future<void> initialize() async {
    requests.clear();
    final store = MemorySessionStore();
    await store.write(session);
    final dio = ApiClientFactory(sessionStore: store).dio;
    api = NotificationApi(dio, store, session);
    repo = AnnouncementRepository(api);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final data = switch (request.path) {
        '/announcements/8' => {'data': {'id': 8, 'title': 'Pertemuan', 'body': 'Sabtu pagi', 'link': 'http://unsafe.org'}},
        '/announcements/8/read' => {'data': {'updated': 1}},
        '/announcements/8/files/pdf' => Uint8List.fromList('%PDF-'.codeUnits),
        '/admin/announcements' => {'data': [draft], 'last_page': 1},
        '/admin/announcements/8/stats' => {'data': {'read': 0, 'total': 0, 'roles': [], 'deliveries': []}},
        '/admin/announcements/preview' => {'data': {'total': 3, 'roles': {'staff': 3}}},
        '/admin/announcements/8/publish' => {'data': {...draft, 'state': 'published'}},
        '/admin/announcements/8' => {'data': draft},
        _ => {'data': [], 'meta': {'last_page': 1, 'unread_count': 0}},
      };
      handler.resolve(Response<dynamic>(requestOptions: request, data: data, statusCode: 200));
    }));
  }

  Widget screen(AnnouncementScreen child) => ProviderScope(
    overrides: [notificationApiProvider.overrideWithValue(api)], child: MaterialApp(home: child),
  );

  test('only credential-free HTTPS without a port', () {
    expect(announcementLink('https://example.org/a?q=1'), isNotNull);
    for (final bad in ['http://site', 'https://user@site', 'https://site:443', 'https://site\\@other', 'javascript:alert(1)']) {
      expect(announcementLink(bad), isNull);
    }
  });

  test('private downloads bind to the current session and disable redirects', () async {
    await initialize();
    await repo.attachment(8, admin: false, pdf: true);
    expect(requests.single.headers['Authorization'], 'Bearer test');
    expect(requests.single.followRedirects, isFalse);
    expect(requests.single.responseType, ResponseType.bytes);
    await api.store.clear();
    await expectLater(repo.detail(8), throwsA(isA<AnnouncementFailure>()));
    expect(requests, hasLength(1));
  });

  test('multipart targeting and WIB publication use management endpoints', () async {
    await initialize();
    await repo.save(8, {'audience': {'type': 'individual', 'role': 'ortu', 'target_id': 42}}, {
      'pdf': MultipartFile.fromBytes([1], filename: 'a.pdf'),
    });
    final form = requests.single.data as FormData;
    expect(Map.fromEntries(form.fields)['audience[target_id]'], '42');
    expect(form.files.single.key, 'pdf');
    await repo.publish(8, start: '2030-10-12T08:00', end: '2030-10-13T08:00');
    expect(requests.last.data, {'publish_at': '2030-10-12T08:00', 'expires_at': '2030-10-13T08:00'});
  });

  testWidgets('reading detail refreshes inbox without treating its IDs as announcement IDs', (tester) async {
    await initialize();
    await tester.pumpWidget(screen(const AnnouncementScreen(id: 8)));
    await tester.pumpAndSettle();
    expect(find.text('Dibaca'), findsOneWidget);
    expect(find.textContaining('unsafe.org'), findsNothing);
    expect(requests.map((r) => r.path), containsAllInOrder(['/announcements/8', '/announcements/8/read', '/notifications']));
    expect(requests[1].method, 'POST');
  });

  testWidgets('admin previews and confirms before publication', (tester) async {
    await initialize();
    await tester.pumpWidget(screen(const AnnouncementScreen(admin: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pertemuan'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Terbitkan sekarang'));
    await tester.tap(find.text('Terbitkan sekarang'));
    // The loading indicator remains animated until the dialog resolves.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Perkiraan: 3 akun'), findsOneWidget);
    expect(requests.last.path, '/admin/announcements/preview');
    await tester.tap(find.text('Terbitkan'));
    await tester.pumpAndSettle();
    expect(find.text('Terbit'), findsOneWidget);
    expect(find.text('Edit draf'), findsNothing);
    expect(requests.where((r) => r.path.endsWith('/publish')), hasLength(1));
  });
}
