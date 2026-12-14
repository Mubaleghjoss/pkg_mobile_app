import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/data/auth_repository.dart';

/// Interceptor palsu: mengembalikan respons yang sudah disiapkan tanpa jaringan.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }
}

ResponseBody _json(String body, int status) => ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late MemorySessionStore store;

  ({Dio dio, _StubAdapter adapter}) build(
    FutureOr<ResponseBody> Function(RequestOptions options) handler, {
    UnauthorizedCallback? onUnauthorized,
  }) {
    final adapter = _StubAdapter(handler);
    final factory = ApiClientFactory(
      sessionStore: store,
      onUnauthorized: onUnauthorized,
    );
    factory.dio.httpClientAdapter = adapter;
    return (dio: factory.dio, adapter: adapter);
  }

  setUp(() => store = MemorySessionStore());

  test('login mengirim field username dan menyimpan sesi', () async {
    final env = build((options) => _json(
          '{"user":{"id":1,"username":"tester_admin","role":"admin",'
          '"permissions":["view_students"]},"token":"tok-123",'
          '"expires_at":"2099-01-01T00:00:00.000Z"}',
          200,
        ));
    final repo = AuthRepository(dio: env.dio, sessionStore: store);

    final result =
        await repo.login(username: 'tester_admin', password: 'tester123');

    expect(result.ok, isTrue);
    expect(result.data!.token, 'tok-123');
    expect(result.data!.can('view_students'), isTrue);

    final sent = env.adapter.requests.single;
    expect(sent.path, '/login');
    expect(sent.data, containsPair('username', 'tester_admin'));
    expect((sent.data as Map).containsKey('email'), isFalse);

    // Sesi tersimpan sehingga request berikutnya membawa bearer token.
    expect((await store.read())!.token, 'tok-123');
  });

  test('request terproteksi menyertakan Authorization Bearer', () async {
    await store.write(const AuthSession(
      token: 'tok-abc',
      expiresAt: null,
      username: 'tester_admin',
      role: 'admin',
      permissions: ['view_students'],
    ));

    final env = build((_) => _json('{"success":true,"data":[]}', 200));
    await env.dio.get<dynamic>('/siswa');

    expect(
      env.adapter.requests.single.headers['Authorization'],
      'Bearer tok-abc',
    );
    expect(env.adapter.requests.single.headers['Accept'], 'application/json');
  });

  test('HTTP 401 membersihkan sesi dan memicu callback', () async {
    await store.write(const AuthSession(
      token: 'expired',
      expiresAt: null,
      username: 'x',
      role: 'admin',
      permissions: [],
    ));

    var called = false;
    final env = build(
      (_) => _json('{"message":"Unauthenticated."}', 401),
      onUnauthorized: () => called = true,
    );

    final response = await env.dio.get<dynamic>('/me');

    expect(response.statusCode, 401);
    expect(called, isTrue);
    expect(await store.read(), isNull);
  });

  const existing = AuthSession(
    token: 'same-token',
    expiresAt: null,
    username: 'active',
    role: 'admin',
    permissions: [],
  );

  test('401 login tiap aktor tidak mengirim bearer atau membuang sesi', () async {
    await store.write(existing);
    var callbacks = 0;
    final env = build(
      (_) => _json('{}', 401),
      onUnauthorized: () => callbacks++,
    );
    env.dio.options.headers['Authorization'] = 'Bearer must-not-be-sent';
    final repo = AuthRepository(dio: env.dio, sessionStore: store);

    final staff = await repo.login(username: 'staff', password: 'wrong');
    final siswa = await repo.loginSiswa(nis: '123', password: 'wrong');
    final ortu = await repo.loginOrtu(username: 'ortu', password: 'wrong');

    expect(staff.error, 'Username atau kata sandi salah.');
    expect(siswa.error, 'NIS atau kata sandi salah.');
    expect(ortu.error, 'Username atau kata sandi salah.');
    expect(env.adapter.requests.map((r) => r.path), [
      '/login', '/siswa/login', '/ortu/login',
    ]);
    for (final request in env.adapter.requests) {
      expect(request.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')));
    }
    expect(callbacks, 0);
    expect(await store.read(), same(existing));
  });

  test('401 request tanpa sesi tidak memicu callback', () async {
    var callbacks = 0;
    final env = build(
      (_) => _json('{}', 401),
      onUnauthorized: () => callbacks++,
    );
    final response = await env.dio.get<dynamic>('/me');
    expect(response.statusCode, 401);
    expect(callbacks, 0);
  });

  test('401 lama tidak menghapus login baru walau token identik', () async {
    await store.write(existing);
    final sent = Completer<void>();
    final rejected = Completer<ResponseBody>();
    var callbacks = 0;
    final env = build((options) {
      if (options.path == '/login') {
        return _json('{"token":"same-token","user":{"username":"new"}}', 200);
      }
      sent.complete();
      return rejected.future;
    }, onUnauthorized: () => callbacks++);
    final repo = AuthRepository(dio: env.dio, sessionStore: store);
    final oldRequest = env.dio.get<dynamic>('/me');
    await sent.future;
    final login = await repo.login(username: 'new', password: 'correct');
    rejected.complete(_json('{}', 401));

    expect(login.ok, isTrue);
    expect((await oldRequest).statusCode, 401);
    expect(callbacks, 0);
    expect(await store.read(), same(login.data));
  });

  test('401 serentak untuk sesi yang sama hanya memicu satu callback', () async {
    await store.write(existing);
    final sent = Completer<void>();
    final rejected = Completer<void>();
    var requests = 0;
    var callbacks = 0;
    final env = build((_) async {
      if (++requests == 2) sent.complete();
      await rejected.future;
      return _json('{}', 401);
    }, onUnauthorized: () => callbacks++);
    final first = env.dio.get<dynamic>('/me');
    final second = env.dio.get<dynamic>('/siswa');
    await sent.future;
    rejected.complete();

    expect((await first).statusCode, 401);
    expect((await second).statusCode, 401);
    expect(callbacks, 1);
    expect(await store.read(), isNull);
  });

  test('401 tetap membuang sesi yang hanya diperbarui profilnya', () async {
    await store.write(existing);
    final sent = Completer<void>();
    final rejected = Completer<ResponseBody>();
    final env = build((options) {
      if (options.path == '/me') {
        return _json('{"user":{"username":"updated-profile"}}', 200);
      }
      sent.complete();
      return rejected.future;
    });
    final repo = AuthRepository(dio: env.dio, sessionStore: store);
    final request = env.dio.get<dynamic>('/siswa');
    await sent.future;
    final profile = await repo.me();
    rejected.complete(_json('{}', 401));

    expect(profile.data?.username, 'updated-profile');
    expect((await request).statusCode, 401);
    expect(await store.read(), isNull);
  });

  test('profil lama tidak menimpa sesi baru', () async {
    await store.write(existing);
    final sent = Completer<void>();
    final stale = Completer<ResponseBody>();
    final env = build((_) {
      sent.complete();
      return stale.future;
    });
    final repo = AuthRepository(dio: env.dio, sessionStore: store);
    final profile = repo.me();
    await sent.future;
    final newer = existing.copyWith(token: 'new-token');
    await store.write(newer);
    stale.complete(_json('{"user":{"username":"stale-profile"}}', 200));

    expect((await profile).ok, isFalse);
    expect(await store.read(), same(newer));
  });

  test('401 token lama tidak menghapus hasil refresh', () async {
    await store.write(existing);
    final sent = Completer<void>();
    final rejected = Completer<ResponseBody>();
    var callbacks = 0;
    final env = build((options) {
      if (options.path == '/refresh') return _json('{"token":"rotated"}', 200);
      sent.complete();
      return rejected.future;
    }, onUnauthorized: () => callbacks++);
    final repo = AuthRepository(dio: env.dio, sessionStore: store);
    final oldRequest = env.dio.get<dynamic>('/siswa');
    await sent.future;
    final refreshed = await repo.refresh();
    rejected.complete(_json('{}', 401));

    expect(refreshed.data?.token, 'rotated');
    expect((await oldRequest).statusCode, 401);
    expect(callbacks, 0);
    expect(await store.read(), same(refreshed.data));
  });

  test('401 membuang sesi juga bila Dio melempar badResponse', () async {
    await store.write(existing);
    var callbacks = 0;
    final env = build((_) => _json('{}', 401), onUnauthorized: () => callbacks++);

    await expectLater(
      env.dio.get<dynamic>('/me', options: Options(validateStatus: (_) => false)),
      throwsA(isA<DioException>()),
    );
    expect(callbacks, 1);
    expect(await store.read(), isNull);
  });

  test('logout ortu yang terlambat tidak membuang sesi pengganti', () async {
    const parent = AuthSession(
      token: 'ortu-token',
      expiresAt: null,
      username: 'parent',
      role: 'ortu',
      permissions: [],
      actor: AuthActor.ortu,
    );
    await store.write(parent);
    final sent = Completer<void>();
    final oldLogout = Completer<ResponseBody>();
    final env = build((_) {
      sent.complete();
      return oldLogout.future;
    });
    final repo = AuthRepository(dio: env.dio, sessionStore: store);
    final logout = repo.logout();
    await sent.future;
    await store.write(existing);
    oldLogout.complete(_json('{}', 200));
    await logout;

    final request = env.adapter.requests.single;
    expect(request.path, '/siswa-account/logout');
    expect(request.headers['Authorization'], 'Bearer ortu-token');
    expect(await store.read(), same(existing));
  });

  test('HTTP 422 dipetakan menjadi fieldErrors tanpa exception', () async {
    final env = build((_) => _json(
          '{"success":false,"error":"Validation failed",'
          '"errors":{"username":["The username field is required."]}}',
          422,
        ));

    final mapped =
        ApiResponseMapper.map(await env.dio.post<dynamic>('/login', data: {}));

    expect(mapped.ok, isFalse);
    expect(mapped.isValidationError, isTrue);
    expect(mapped.fieldErrors!['username'], isNotEmpty);
  });

  test('HTTP 429 rate limit login terdeteksi', () async {
    final env = build((_) => _json(
          '{"error":"Too many login attempts. Please try again in 300 seconds."}',
          429,
        ));
    final repo = AuthRepository(dio: env.dio, sessionStore: store);

    final result = await repo.login(username: 'a', password: 'b');

    expect(result.ok, isFalse);
    expect(result.isRateLimited, isTrue);
    expect(result.error, contains('Too many login attempts'));
  });

  test('logout tetap membersihkan sesi walau server error', () async {
    await store.write(const AuthSession(
      token: 'tok',
      expiresAt: null,
      username: 'x',
      role: 'admin',
      permissions: [],
    ));
    final env = build((_) => _json('{"message":"Server Error"}', 500));
    final repo = AuthRepository(dio: env.dio, sessionStore: store);

    await repo.logout();

    expect(await store.read(), isNull);
  });
}
