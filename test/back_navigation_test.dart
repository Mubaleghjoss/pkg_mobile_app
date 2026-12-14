import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/app/router.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';

void main() {
  late GoRouter router;

  Future<void> pasangAplikasi(
    WidgetTester tester, {
    required String lokasiAwal,
    AuthActor actor = AuthActor.staff,
  }) async {
    router = GoRouter(
      initialLocation: lokasiAwal,
      routes: [
        ShellRoute(
          builder: (_, state, child) => HomeShell(state: state, child: child),
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Center(child: Text('tab pertama')),
            ),
            GoRoute(
              path: '/monitoring',
              builder: (_, _) => const Center(child: Text('monitoring anak')),
            ),
            GoRoute(
              path: NavigationPolicy.parentProfilePath,
              builder: (_, _) => const Center(child: Text('profil orang tua')),
            ),
            GoRoute(
              path: '/kalender',
              builder: (_, _) => const Center(child: Text('kalender')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith(() => _Auth(actor))],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('back dari deep link kalender staff kembali ke Beranda', (
    tester,
  ) async {
    await pasangAplikasi(tester, lokasiAwal: '/kalender');

    expect(router.state.uri.path, '/kalender');
    expect(tester.widget<PopScope<Object?>>(_popScopeShell).canPop, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/');
    expect(find.text('tab pertama'), findsOneWidget);
  });

  testWidgets('rute kalender mengganti isi shell segera setelah navigasi', (
    tester,
  ) async {
    await pasangAplikasi(tester, lokasiAwal: '/');
    expect(find.text('tab pertama'), findsOneWidget);

    router.go('/kalender');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(router.state.uri.path, '/kalender');
    expect(find.text('kalender'), findsOneWidget);
    expect(find.text('tab pertama'), findsNothing);
  });

  testWidgets('tab orang tua tetap di bawah dan back kembali ke Anak', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 600);
    addTearDown(tester.view.reset);
    await pasangAplikasi(tester, lokasiAwal: '/monitoring', actor: AuthActor.ortu);

    final bar = find.byType(NavigationBar);
    int selected() => tester.widget<NavigationBar>(bar).selectedIndex;
    expect(find.byType(NavigationRail), findsNothing);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byTooltip('Profil')),
      findsNothing,
    );
    expect(find.text('monitoring anak'), findsOneWidget);
    expect(selected(), 0);

    await tester.tap(find.descendant(of: bar, matching: find.text('Profil')));
    await tester.pumpAndSettle();
    expect(find.text('profil orang tua'), findsOneWidget);
    expect(selected(), 1);
    expect(tester.widget<PopScope<Object?>>(_popScopeShell).canPop, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('monitoring anak'), findsOneWidget);
    expect(selected(), 0);
    expect(tester.widget<PopScope<Object?>>(_popScopeShell).canPop, isTrue);

    router.push<void>('/kalender');
    await tester.pumpAndSettle();
    expect(find.text('kalender'), findsOneWidget);
    expect(selected(), 0);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('monitoring anak'), findsOneWidget);
  });

  testWidgets('di tab pertama back diizinkan menutup aplikasi', (tester) async {
    await pasangAplikasi(tester, lokasiAwal: '/');

    expect(tester.widget<PopScope<Object?>>(_popScopeShell).canPop, isTrue);
  });
}

class _Auth extends AuthController {
  _Auth(this.actor);
  final AuthActor actor;

  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(
      token: 'test', expiresAt: null, username: 'tester',
      role: actor == AuthActor.staff ? 'teacher' : null,
      permissions: const [], actor: actor,
    ),
  );
}

final _popScopeShell = find.byWidgetPredicate(
  (widget) =>
      widget is PopScope<Object?> &&
      (widget.child is Scaffold || widget.child is Row),
  description: 'PopScope milik HomeShell',
);
