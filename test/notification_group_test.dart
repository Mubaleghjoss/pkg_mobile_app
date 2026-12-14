import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/notifications/group_messages_screen.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';

void main() {
  const user = AuthSession(token: 'test', expiresAt: null, username: 's',
      role: 'siswa', permissions: [], actor: AuthActor.siswa);

  test('same bearer re-login cannot finish detail or mark read', () async {
    final store = MemorySessionStore();
    await store.write(user);
    final dio = ApiClientFactory(sessionStore: store).dio;
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) async {
      requests.add(request);
      await store.write(user);
      handler.resolve(Response<dynamic>(requestOptions: request, statusCode: 200, data: {
        'data': {'id': 456, 'category': 'chat', 'title': 'Chat', 'body': 'Buka',
          'created_at': '2026-10-01', 'target': {'type': 'chat_group', 'id': 91}},
      }));
    }));
    final center = NotificationCenter(NotificationApi(dio, store, user));
    expect(await center.open(456), isNull);
    expect(requests.single.path, '/notifications/456');
    expect(requests.single.headers['Authorization'], 'Bearer test');
    expect(requests.single.followRedirects, isFalse);
  });

  testWidgets('read-only group pages suppress attachments and clear on revocation', (tester) async {
    final store = MemorySessionStore();
    await store.write(user);
    final dio = ApiClientFactory(sessionStore: store).dio;
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final page = request.queryParameters['page'];
      handler.resolve(Response<dynamic>(requestOptions: request, statusCode: page == 2 ? 404 : 200, data: {
        'meta': {'current_page': 1, 'last_page': 2},
        'data': [
          {'id': 2, 'message_type': 'text', 'message': 'Halo'},
          {'id': 1, 'message_type': 'attachment', 'message': '/private/file'},
        ],
      }));
    }));
    final api = NotificationApi(dio, store, user);
    await tester.pumpWidget(ProviderScope(
      overrides: [notificationApiProvider.overrideWithValue(api)],
      child: const MaterialApp(home: GroupMessagesScreen(id: 91)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Halo'), findsOneWidget);
    expect(find.text('/private/file'), findsNothing);
    await tester.tap(find.text('Pesan sebelumnya'));
    await tester.pumpAndSettle();
    expect(find.text('Halo'), findsNothing);
    expect(find.text('Buka notifikasi'), findsOneWidget);
    expect(requests.map((r) => r.queryParameters['page']), [1, 2]);
    for (final request in requests) {
      expect(request.method, 'GET');
      expect(request.path, '/mobile/chat/groups/91/messages');
      expect(request.headers['Authorization'], 'Bearer test');
      expect(request.followRedirects, isFalse);
    }
  });
}
