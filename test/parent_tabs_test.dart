import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/app/router.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('parent tabs, profile deep link and safe logout footer', (
    tester,
  ) async {
    const safeBottom = 48.0;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    tester.view.padding = const FakeViewPadding(bottom: safeBottom);
    tester.view.viewPadding = const FakeViewPadding(bottom: safeBottom);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'PK Generus', packageName: 'test', version: '1.0',
      buildNumber: '1', buildSignature: '',
    );
    final requests = <String>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options.path);
        handler.resolve(Response<dynamic>(
          requestOptions: options,
          statusCode: 200,
          data: {
            'success': true,
            'data': switch (options.path) {
              '/ortu/ringkasan' => {'siswa': {'nama': 'Nama Anak'}},
              _ => <dynamic>[],
            },
          },
        ));
      },
    ));
    addTearDown(dio.close);
    final auth = _ParentAuth();
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(() => auth),
      dioProvider.overrideWithValue(dio),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    router.go('/profil');
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    final logout = find.widgetWithText(FilledButton, 'Keluar dari akun');
    expect(router.state.uri.path, NavigationPolicy.parentProfilePath);
    expect(requests, isEmpty);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Pesan'), findsNothing);
    expect(logout.hitTestable(), findsOneWidget);
    expect(tester.getRect(logout).bottom, lessThan(tester.getRect(bar).top));
    for (final destination in [find.text('Anak'), find.text('Profil')]) {
      final navLabel = find.descendant(of: bar, matching: destination);
      expect(navLabel.hitTestable(), findsOneWidget);
      expect(tester.getRect(navLabel).bottom, lessThanOrEqualTo(600 - safeBottom));
    }

    final password = find.text('Ganti password');
    await tester.scrollUntilVisible(password.hitTestable(), 100);
    await tester.tap(password);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/profil/password');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, NavigationPolicy.parentProfilePath);

    await tester.tap(find.descendant(of: bar, matching: find.text('Anak')));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/monitoring');
    expect(find.text('Nama Anak'), findsOneWidget);
    expect(find.text('Ringkasan progres'), findsOneWidget);
    expect(requests, unorderedEquals(['/ortu/ringkasan', '/ortu/tugas', '/ortu/presensi']));

    await tester.tap(find.descendant(of: bar, matching: find.text('Profil')));
    await tester.pumpAndSettle();
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(auth.logoutCalls, 0);
    expect(logout.hitTestable(), findsOneWidget);

    await tester.tap(find.descendant(of: bar, matching: find.text('Anak')));
    await tester.pumpAndSettle();
    expect(requests.where((path) => path == '/ortu/ringkasan'), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}

class _ParentAuth extends AuthController {
  int logoutCalls = 0;

  @override
  AuthState build() => const AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(
      token: 'parent-test', expiresAt: null, username: 'ortu',
      actor: AuthActor.ortu, role: 'ortu', permissions: [],
    ),
  );

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}
