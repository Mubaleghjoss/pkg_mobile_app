import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/theme.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/auth/presentation/login_screen.dart';
import 'package:pkgenerus_app/features/dashboard/data/dashboard_repository.dart';
import 'package:pkgenerus_app/features/dashboard/presentation/dashboard_screen.dart';
import 'package:pkgenerus_app/shared/widgets/pkg_logo.dart';
import 'package:pkgenerus_app/shared/widgets/state_widgets.dart';

class _OfflineAuth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

Widget _app(Widget home, {double scale = 2, bool dark = false}) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith(_OfflineAuth.new),
    dashboardStatsProvider.overrideWith((ref) async => const DashboardStats(
      totalStudents: 1234, presentToday: 1200, absentToday: 30, lateToday: 4,
    )),
    recentActivitiesProvider.overrideWith((ref) async => <RecentActivity>[]),
  ],
  child: MaterialApp(
    theme: dark ? PkgTheme.dark() : PkgTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale), disableAnimations: true,
      ),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  testWidgets('login roles wrap on narrow displays and change the identifier', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const LoginScreen(), dark: true));
    await tester.pumpAndSettle();
    for (final entry in {'Siswa': 1, 'Orang tua': 2, 'Pamong': 0}.entries) {
      final chip = find.text(entry.key);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('id-${entry.value}')), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Scan QR presensi tanpa login'));
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 1024.0]) {
    testWidgets('dashboard adapts to pane width $width without clipping metrics', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
        const Scaffold(body: DashboardScreen()),
        scale: width == 320 ? 2 : 1,
      ));
      await tester.pumpAndSettle();
      final first = tester.getTopLeft(find.text('1234'));
      final second = tester.getTopLeft(find.text('1200'));
      if (width == 320) {
        expect(second.dy, greaterThan(first.dy));
      } else {
        expect(second.dx, greaterThan(first.dx));
      }
      await tester.scrollUntilVisible(find.text('Belum ada aktivitas.'), 200);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('compact wordmark prioritizes the active destination', (tester) async {
    await tester.pumpWidget(_app(const Scaffold(body: SizedBox(
      width: 160, height: 76, child: PkgWordmark(subtitle: 'Verifikasi'),
    ))));
    expect(find.text('Verifikasi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('transport errors are translated but validation stays specific', () {
    expect(friendlyError('Exception: SocketException: failed host lookup'), contains('internet'));
    expect(friendlyError('Exception: NIS wajib diisi'), 'NIS wajib diisi');
  });
}
