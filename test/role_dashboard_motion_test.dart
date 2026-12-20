import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/app/router.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/dashboard/data/dashboard_repository.dart';
import 'package:pkgenerus_app/features/dashboard/presentation/dashboard_screen.dart';
import 'package:pkgenerus_app/features/dashboard/presentation/student_summary.dart';
import 'package:pkgenerus_app/features/tugas/data/tugas_pkg.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Staff extends AuthController {
  _Staff(this.role);
  final String role;

  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: AuthSession(
    token: 'test', expiresAt: null, username: 'Ayu', actor: AuthActor.staff,
    role: role, permissions: const [],
  ));
}

void main() {
  test('incomplete stats are not reported as zero attendance', () {
    expect(() => DashboardStats.fromJson({'total_students': 25}), throwsFormatException);
  });

  testWidgets('admin search includes groups, clears and handles no matches', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdminTasksHub(canManageBinaan: true))));
    await tester.enterText(find.byType(TextField), ' pPg ');
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationLink>(find.byType(NavigationLink)).path, '/profil/admin/materi?group=PPG');
    await tester.enterText(find.byType(TextField), 'akun');
    await tester.pumpAndSettle();
    expect(find.text('Kelola akun'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Menu tidak ditemukan.'), findsOneWidget);
    await tester.tap(find.byTooltip('Hapus pencarian'));
    await tester.pumpAndSettle();
    expect(find.text('Atur Binaan'), findsOneWidget);
  });

  testWidgets('student summary shows potential, not verified points', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Scaffold(
      body: StudentSummary(summary: TugasHarianMeta(date: '2026-03-10', total: 4, selesai: 3, sisa: 1, poinTerkumpul: 57)),
    )));
    await tester.pumpAndSettle();
    expect(find.text('57 poin potensi'), findsOneWidget);
    expect(tester.widget<PkgProgressRing>(find.byType(PkgProgressRing)).value, .75);
  });

  for (final role in ['admin', 'teacher']) {
    testWidgets('$role sees scoped actions and isolated scroll offsets', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 640);
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [
        authControllerProvider.overrideWith(() => _Staff(role)),
        dashboardStatsProvider.overrideWith((ref) async => const DashboardStats(
          totalStudents: 25, presentToday: 24, absentToday: 1, lateToday: 0,
        )),
        recentActivitiesProvider.overrideWith((ref) async => List.generate(12, (i) => RecentActivity(
          id: i, studentName: 'Siswa $i', action: 'hadir', time: '12:00',
        ))),
      ]);
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(routerConfig: router)));
      await tester.pumpAndSettle();
      expect(find.text('Siaran'), role == 'teacher' ? findsNothing : findsOneWidget);
      expect(find.text('Catat'), findsNothing);
      expect(find.text('Tinjau presensi'), findsNothing);
      if (role == 'teacher') {
        expect(find.text('Aksi hari ini'), findsOneWidget);
        return;
      }
      final bar = find.byType(NavigationBar);
      double offset() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      await tester.drag(find.byType(ListView).first, const Offset(0, -430));
      await tester.pumpAndSettle();
      final previous = offset();
      expect(previous, greaterThan(100));
      await tester.tap(find.descendant(of: bar, matching: find.text('Tugas')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(offset(), 0);
      await tester.tap(find.descendant(of: bar, matching: find.text('Beranda')));
      await tester.pumpAndSettle();
      expect(offset(), closeTo(previous, 1));
    });
  }
}
