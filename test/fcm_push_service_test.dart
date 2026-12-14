import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/notifications/fcm_push_service.dart';
import 'package:pkgenerus_app/core/notifications/local_notifications.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';

class _Alerts extends FlutterLocalNotifikasi {
  final shown = <(String, String, String, NotificationTone)>[];

  @override
  Future<void> init() async {}

  @override
  Future<void> tampilkanDenganRute({
    required int id,
    required String judul,
    required String isi,
    required String route,
    NotificationTone tone = NotificationTone.legacy,
  }) async {
    shown.add((judul, isi, route, tone));
  }
}

class _Messaging implements PushMessaging {
  final foreground = StreamController<RemoteMessage>.broadcast(sync: true);
  final opened = StreamController<RemoteMessage>.broadcast(sync: true);
  final refresh = StreamController<String>.broadcast(sync: true);
  final tokenRequested = Completer<void>();
  Future<String?> Function() currentToken = () async => 'initial-token';
  RemoteMessage? initialMessage;
  int initialReads = 0;
  int failures = 0;

  @override
  Future<void> initialize() async {
    if (failures > 0) {
      failures--;
      throw StateError('Firebase unavailable');
    }
  }

  @override
  Future<void> enable() async {}

  @override
  Stream<RemoteMessage> get foregroundMessages => foreground.stream;
  @override
  Stream<RemoteMessage> get openedMessages => opened.stream;
  @override
  Stream<String> get tokenRefreshes => refresh.stream;

  @override
  Future<RemoteMessage?> getInitialMessage() async {
    initialReads++;
    return initialMessage;
  }

  @override
  Future<String?> getToken() {
    if (!tokenRequested.isCompleted) tokenRequested.complete();
    return currentToken();
  }

  Future<void> dispose() async {
    await foreground.close();
    await opened.close();
    await refresh.close();
  }
}

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final arrivals = StreamController<RequestOptions>.broadcast(sync: true);
  FutureOr<ResponseBody> Function(RequestOptions, Future<void>?)? respond;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    arrivals.add(options);
    final handler = respond;
    return handler == null
        ? ResponseBody.fromString('{}', 200)
        : await handler(options, cancelFuture);
  }
}

const _a = AuthSession(
  token: 'bearer-a', expiresAt: null, username: 'a', role: null, permissions: [],
);
const _b = AuthSession(
  token: 'bearer-b', expiresAt: null, username: 'b', role: null, permissions: [],
  actor: AuthActor.siswa,
);

ResponseBody _loginResponse(String token) => ResponseBody.fromString(
  '{"token":"$token"}',
  200,
  headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
);

void main() {
  late MemorySessionStore store;
  late _Messaging messaging;
  late _Adapter adapter;
  late FcmPushService service;
  late Dio dio;

  setUp(() {
    store = MemorySessionStore();
    messaging = _Messaging();
    adapter = _Adapter();
    dio = ApiClientFactory(sessionStore: store).dio..httpClientAdapter = adapter;
    service = FcmPushService(
      dio: dio,
      sessionStore: store,
      notifications: const NotifikasiLokalNoop(),
      messaging: messaging,
    );
  });

  tearDown(() async {
    service.dispose();
    dio.close(force: true);
    await messaging.dispose();
    await adapter.arrivals.close();
  });

  test('foreground uses only category and valid inbox key; no duplicate or private text', () async {
    await store.write(_a);
    messaging.currentToken = () async => null;
    final alerts = _Alerts();
    service.dispose();
    service = FcmPushService(dio: dio, sessionStore: store, notifications: alerts, messaging: messaging)
      ..allowForeground = ((id) async => id == 400000001)
      ..setSession(_a);
    await service.retry();
    const notice = RemoteMessage(data: {
      'notification_id': '400000001', 'category': 'submission',
      'title': 'private', 'body': 'secret', 'route': '/chat',
    });
    messaging.foreground
      ..add(notice)
      ..add(notice)
      ..add(const RemoteMessage(data: {'notification_id': '22'}));
    await Future<void>.delayed(Duration.zero);
    expect(alerts.shown.single, ('PKGenerus', 'Ada aktivitas baru. Buka aplikasi untuk melihatnya.',
        '/notifications/400000001', NotificationTone.task));
    expect(adapter.requests, isEmpty);
  });

  test('retries setup, handles the cold tap once and releases all streams', () async {
    await store.write(_a);
    messaging.failures = 1;
    messaging.initialMessage = const RemoteMessage(data: {'route': '/tugas'});
    final routes = <String>[];
    service.setRouteHandler(routes.add);

    service.setSession(_a);
    await service.retry();
    expect(messaging.foreground.hasListener, isFalse);
    expect(adapter.requests, isEmpty);

    final registration = adapter.arrivals.stream.first;
    await service.retry();
    final request = await registration;
    expect(request.headers['Authorization'], 'Bearer bearer-a');
    expect(request.data, containsPair('token', 'initial-token'));
    expect(routes, ['/tugas']);
    expect(messaging.initialReads, 1);

    await store.clear();
    service.setSession(null);
    expect(messaging.refresh.hasListener, isFalse);
    expect(messaging.opened.hasListener, isFalse);
    expect(messaging.foreground.hasListener, isFalse);
    messaging.refresh.add('logged-out');
    expect(adapter.requests, hasLength(1));
  });

  test('a late token lookup from the old session cannot register for the new account', () async {
    await store.write(_a);
    final oldLookup = Completer<String?>();
    messaging.currentToken = () => oldLookup.future;
    service.setSession(_a);
    final oldSetup = service.retry();
    await messaging.tokenRequested.future;

    await store.write(_b);
    messaging.currentToken = () async => 'token-b';
    final registration = adapter.arrivals.stream.first;
    service.setSession(_b);
    oldLookup.complete('token-a');
    await oldSetup;
    final request = await registration;
    expect(request.headers['Authorization'], 'Bearer bearer-b');
    expect(request.data, containsPair('token', 'token-b'));
    expect(adapter.requests, hasLength(1));
  });

  test('store change blocks refresh before the auth listener catches up', () async {
    await store.write(_a);
    messaging.currentToken = () async => null;
    service.setSession(_a);
    await service.retry();
    await store.write(_b);
    messaging.refresh.add('not-for-b');

    // Flush the async session-store check before switching the active service.
    await store.readSnapshot();
    await Future<void>.delayed(Duration.zero);
    expect(adapter.requests, isEmpty);
  });

  test('a fresh login does not navigate to a discarded cold notification', () async {
    service.discardInitialMessage();
    messaging.initialMessage = const RemoteMessage(data: {'route': '/tugas'});
    final routes = <String>[];
    service.setRouteHandler(routes.add);
    await store.write(_a);
    messaging.currentToken = () async => null;
    service.setSession(_a);
    await service.retry();
    expect(messaging.initialReads, 0);
    expect(routes, isEmpty);
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(store),
      dioProvider.overrideWithValue(dio),
      fcmPushServiceProvider.overrideWithValue(service),
    ]);
    addTearDown(container.dispose);
    container.listen(authControllerProvider, (_, next) {
      service.setSession(next.isAuthenticated ? next.session : null);
    });
    return container;
  }

  test('explicit logout revokes each attempted token before auth logout', () async {
    adapter.respond = (request, _) {
      if (request.path == '/login') {
        return _loginResponse('bearer-a');
      }
      // An unsuccessful registration still counts as an attempt.
      if (request.path == '/mobile/device-token' && request.method == 'POST') {
        return ResponseBody.fromString('{}', 500);
      }
      return ResponseBody.fromString('{}', 200);
    };
    final auth = makeContainer().read(authControllerProvider.notifier);
    final initial = adapter.arrivals.stream.firstWhere((request) =>
        request.path == '/mobile/device-token' && request.method == 'POST');
    expect(await auth.login(username: 'a', password: 'password'), isTrue);
    await initial;
    final refreshed = adapter.arrivals.stream.firstWhere((request) =>
        request.path == '/mobile/device-token' && request.method == 'POST');
    messaging.refresh.add('refreshed-token');
    await refreshed;
    final repeated = adapter.arrivals.stream.firstWhere((request) =>
        request.path == '/mobile/device-token' && request.method == 'POST');
    messaging.refresh.add('refreshed-token');
    await repeated;

    await auth.logout();

    final cleanup = adapter.requests.where((request) =>
        request.method == 'DELETE' || request.path == '/logout').toList();
    expect(cleanup.map((request) => request.path), [
      '/mobile/device-token', '/mobile/device-token', '/logout',
    ]);
    expect(cleanup.take(2).map((request) => (request.data as Map)['token']),
        unorderedEquals(['initial-token', 'refreshed-token']));
    expect(cleanup.map((request) => request.headers['Authorization']),
        everyElement('Bearer bearer-a'));
    expect(await store.read(), isNull);
  });

  test('a stalled push DELETE is canceled without blocking auth logout', () async {
    final canceled = Completer<void>();
    adapter.respond = (request, cancelFuture) async {
      if (request.path == '/login') {
        return _loginResponse('bearer-a');
      }
      if (request.method == 'DELETE') {
        await cancelFuture!;
        canceled.complete();
      }
      return ResponseBody.fromString('{}', 200);
    };
    final auth = makeContainer().read(authControllerProvider.notifier);
    final registration = adapter.arrivals.stream.firstWhere((request) =>
        request.path == '/mobile/device-token' && request.method == 'POST');
    expect(await auth.login(username: 'a', password: 'password'), isTrue);
    await registration;

    await auth.logout().timeout(const Duration(seconds: 5));

    await canceled.future.timeout(const Duration(seconds: 1));
    expect(adapter.requests.last.path, '/logout');
    expect(await store.read(), isNull);
  });

  test('re-login cancels old push cleanup and preserves the new session', () async {
    final canceled = Completer<void>();
    adapter.respond = (request, cancelFuture) async {
      if (request.path == '/login') {
        final username = (request.data as Map)['username'];
        return _loginResponse('bearer-$username');
      }
      if (request.method == 'DELETE') {
        await cancelFuture!;
        canceled.complete();
      }
      return ResponseBody.fromString('{}', 200);
    };
    final container = makeContainer();
    final auth = container.read(authControllerProvider.notifier);
    final registration = adapter.arrivals.stream.firstWhere((request) =>
        request.path == '/mobile/device-token' && request.method == 'POST');
    expect(await auth.login(username: 'a', password: 'password'), isTrue);
    await registration;
    final deletion = adapter.arrivals.stream.firstWhere((request) =>
        request.method == 'DELETE');
    final logout = auth.logout();
    expect((await deletion).headers['Authorization'], 'Bearer bearer-a');

    expect(await auth.login(username: 'b', password: 'password'), isTrue);
    await canceled.future;
    await logout;

    expect(adapter.requests.where((request) => request.path == '/logout'),
        isEmpty);
    expect((await store.read())?.token, 'bearer-b');
    expect(container.read(authControllerProvider).session?.token, 'bearer-b');
  });

  test('refresh uses emitted token and ignores an older pending token lookup', () async {
    await store.write(_a);
    final lookup = Completer<String?>();
    messaging.currentToken = () => lookup.future;
    service.setSession(_a);
    final setup = service.retry();
    await messaging.tokenRequested.future;
    final registration = adapter.arrivals.stream.first;
    messaging.refresh.add('refreshed-token');
    lookup.complete('old-token');
    await setup;
    expect((await registration).data, containsPair('token', 'refreshed-token'));
    expect(adapter.requests, hasLength(1));
  });
}
