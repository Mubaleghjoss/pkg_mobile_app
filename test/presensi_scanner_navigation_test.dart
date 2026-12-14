import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/app/router.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/presensi/application/presensi_access.dart';

void main() {
  test('rute Presensi tetap menyediakan scanner QR', () {
    expect(HomeShell.fabActionPathForLocation('/presensi'), '/scan-qr');
    expect(HomeShell.fabActionPathForLocation('/'), isNull);
    expect(HomeShell.fabActionPathForLocation('/kelas'), isNull);
    expect(HomeShell.fabActionPathForLocation('/karakter'), isNull);
  });

  test('staff dengan salah satu izin baca/tulis dapat membuka daftar', () {
    for (final permission in ['view_attendance', 'manage_attendance', '*']) {
      final policy = _policy(permissions: [permission]);
      expect(policy.redirectAuthenticated('/presensi'), isNull);
      expect(policy.redirectAuthenticated('/presensi/statistik'), isNull);
      expect(policy.redirectAuthenticated('/presensi/baru'), '/presensi');
    }
  });

  test('capability manual tanpa izin baca membuka form, bukan statistik', () {
    for (final capability in [manualAttendanceBinaan, manualAttendanceAllStudents]) {
      final policy = _policy(permissions: [capability]);
      expect(policy.redirectAuthenticated('/presensi'), isNull);
      expect(policy.redirectAuthenticated('/presensi/baru'), isNull);
      expect(policy.redirectAuthenticated('/presensi/statistik'), '/presensi');
    }
    final noPermission = _policy();
    expect(noPermission.destinations.map((tab) => tab.path), ['/', '/verifikasi']);
    expect(noPermission.redirectAuthenticated('/presensi'), '/');
    expect(noPermission.redirectAuthenticated('/presensi/baru'), '/');
  });

  test('Binaan menerima izin lihat atau kelola siswa, bukan izin kelas', () {
    for (final permission in ['view_students', 'manage_students']) {
      expect(_policy(permissions: [permission]).redirectAuthenticated('/kelas'), isNull);
    }
    expect(_policy(permissions: ['view_classes']).redirectAuthenticated('/kelas'), '/');
  });

  test('scanner QR publik dan tracer tidak tersedia bagi ortu', () {
    for (final actor in AuthActor.values) {
      final policy = _policy(actor: actor);
      expect(policy.redirectAuthenticated('/scan-qr'), isNull);
      expect(HomeShell.canScanQuranBarcode(actor), actor != AuthActor.ortu);
      expect(
        policy.redirectAuthenticated('/quran/tracer'),
        actor == AuthActor.ortu ? '/monitoring' : null,
      );
    }
  });
}

NavigationPolicy _policy({
  AuthActor actor = AuthActor.staff,
  List<String> permissions = const [],
}) => NavigationPolicy(AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(
    token: 'test', expiresAt: null, username: 'tester',
    role: 'teacher', permissions: permissions, actor: actor,
  ),
));
