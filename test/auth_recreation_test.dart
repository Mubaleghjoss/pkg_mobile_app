import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final role in ['admin', 'guru', 'teacher', 'siswa', 'ortu']) {
    test('$role login survives fresh controller and secure store', () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final actor = AuthActor.parse(role);
      final paths = <String>[];
      ProviderContainer start() {
        final store = SecureSessionStore();
        final dio = ApiClientFactory(sessionStore: store).dio;
        dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
          paths.add(request.path);
          final user = {'role': role, 'id': 42, 'username': 'demo'};
          final payload = request.path.endsWith('/login')
              ? {'token': 'fixture', 'user': user, 'expires_in_days': 7}
              : actor.isGenerus ? {'data': user} : {'user': user};
          handler.resolve(Response(requestOptions: request, statusCode: 200, data: payload));
        }));
        return ProviderContainer(overrides: [
          sessionStoreProvider.overrideWithValue(store),
          dioProvider.overrideWithValue(dio),
        ]);
      }

      Future<AuthState> restored(ProviderContainer container) {
        final ready = Completer<AuthState>();
        container.listen(authControllerProvider, (_, next) {
          if (!ready.isCompleted && next.status != AuthStatus.unknown) ready.complete(next);
        }, fireImmediately: true);
        return ready.future.timeout(const Duration(seconds: 5));
      }

      final first = start();
      expect((await restored(first)).status, AuthStatus.unauthenticated);
      final controller = first.read(authControllerProvider.notifier);
      final success = await switch (actor) {
        AuthActor.siswa => controller.loginSiswa(nis: '123', password: 'demo'),
        AuthActor.ortu => controller.loginOrtu(username: 'demo', password: 'demo'),
        AuthActor.staff => controller.login(username: 'demo', password: 'demo'),
      };
      expect(success, isTrue);
      first.dispose();
      final second = start();
      addTearDown(second.dispose);
      final state = await restored(second);
      expect(state.isAuthenticated, isTrue);
      expect(state.session?.role, role);
      expect(state.session?.actor, actor);
      expect(state.session?.token, 'fixture');
      expect(paths, [actor.isGenerus ? '/$role/login' : '/login',
        actor.isGenerus ? '/siswa-account/me' : '/me']);
    });
  }
}
