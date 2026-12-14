import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'pkg_auth_session_v1';
const _session = AuthSession(
  token: 'test-token',
  expiresAt: null,
  username: 'parent',
  role: 'ortu',
  permissions: [],
  actor: AuthActor.ortu,
);

class _FailingStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: 'secure-read-failed');

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: 'secure-write-failed');

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: 'secure-delete-failed');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('healthy secure storage restores the session and actor in a new store',
      () async {
    final store = SecureSessionStore();
    await store.write(_session);

    final restored = await SecureSessionStore().read();
    expect(restored?.token, _session.token);
    expect(restored?.actor, AuthActor.ortu);
    expect(store.usingFallback, isFalse);
    expect((await SharedPreferences.getInstance()).containsKey(_key), isFalse);

    await store.clear();
    expect(await SecureSessionStore().read(), isNull);
  });

  test('legacy plaintext is ignored and untouched, even if secure storage fails',
      () async {
    final legacy = jsonEncode(_session.toJson());
    SharedPreferences.setMockInitialValues({_key: legacy});
    final prefs = await SharedPreferences.getInstance();
    final store = SecureSessionStore(storage: _FailingStorage());

    expect(await SecureSessionStore().read(), isNull);
    expect(await store.read(), isNull);
    expect(store.usingFallback, isTrue);

    final current = _session.copyWith(token: 'in-memory-only');
    await store.write(current);
    expect(await store.read(), same(current));
    expect(await SecureSessionStore(storage: _FailingStorage()).read(), isNull);
    expect(prefs.getString(_key), legacy);

    await store.clear();
    expect(await store.read(), isNull);
    expect(store.usingFallback, isTrue);
    expect(prefs.getString(_key), legacy);
  });

  test('failed secure write after successful restore uses the new in-memory session',
      () async {
    FlutterSecureStorage.setMockInitialValues({_key: jsonEncode(_session.toJson())});
    final store = SecureSessionStore(storage: _WriteFailureStorage());
    expect((await store.read())?.token, _session.token);

    final current = _session.copyWith(token: 'new-token');
    await store.write(current);
    expect(store.usingFallback, isTrue);
    expect(await store.read(), same(current));
    expect((await SharedPreferences.getInstance()).containsKey(_key), isFalse);

    await store.clear();
    expect(await store.read(), isNull);
    expect(store.usingFallback, isFalse);
    expect(await SecureSessionStore().read(), isNull);
  });
}

class _WriteFailureStorage extends FlutterSecureStorage {
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: 'secure-write-failed');
}
