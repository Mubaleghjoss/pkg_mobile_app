import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/profil/presentation/profil_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('logout stays above system navigation and cancel keeps session', (
    tester,
  ) async {
    const size = Size(320, 600);
    const insets = FakeViewPadding(left: 12, right: 8, bottom: 48);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final auth = _FakeAuthController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith(() => auth)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const ProfilScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final logout = find.widgetWithText(FilledButton, 'Keluar dari akun');
    final list = find.byType(ListView);
    final initialBounds = tester.getRect(logout);
    expect(initialBounds.bottom, size.height - insets.bottom - 12);
    expect(initialBounds.left, insets.left + 16);
    expect(initialBounds.right, size.width - insets.right - 16);
    expect(tester.getRect(list).left, insets.left);
    expect(tester.getRect(list).right, size.width - insets.right);
    expect(tester.getRect(list).bottom, lessThan(initialBounds.top));
    expect(logout.hitTestable(), findsOneWidget);
    final button = tester.widget<FilledButton>(logout);
    expect(
      button.style!.backgroundColor!.resolve({}),
      Theme.of(tester.element(logout)).colorScheme.error,
    );

    await tester.scrollUntilVisible(find.text('Fitur server'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Fitur server').hitTestable(), findsOneWidget);
    expect(tester.getRect(logout), initialBounds);

    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.text('Keluar dari akun?'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(logout.hitTestable(), findsOneWidget);
    expect(auth.logoutCalls, 0);
    expect(tester.takeException(), isNull);
  });
}

class _FakeAuthController extends AuthController {
  int logoutCalls = 0;

  @override
  AuthState build() => const AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(
      token: 'test-token',
      expiresAt: null,
      username: 'profil_test',
      displayName: 'Nama Pengguna Profil',
      role: 'siswa',
      actor: AuthActor.siswa,
      permissions: ['materi.baca'],
    ),
  );

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AuthState(status: AuthStatus.unauthenticated);
  }
}
