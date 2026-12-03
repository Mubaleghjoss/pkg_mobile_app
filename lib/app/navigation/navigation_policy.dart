import 'package:flutter/material.dart';

import '../../core/storage/session_store.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/presensi/application/presensi_access.dart';

enum StaffRole {
  admin,
  pamong,
  pkgManager,
  guru,
  other;

  static StaffRole? of(AuthSession? session) {
    if (session?.actor != AuthActor.staff) return null;
    return switch (session?.role) {
      'admin' => admin,
      'teacher' => pamong,
      'pkg_manager' => pkgManager,
      'guru' => guru,
      _ => other,
    };
  }
}

typedef PrimaryDestination = ({String path, String label, IconData icon});

class NavigationPolicy {
  const NavigationPolicy(this.auth);

  final AuthState auth;

  AuthActor? get actor => auth.session?.actor;
  bool get isStaff => actor == AuthActor.staff;
  bool get isAdmin =>
      auth.isAuthenticated && StaffRole.of(auth.session) == StaffRole.admin;

  String get home => switch (actor) {
    AuthActor.siswa => '/tugas',
    AuthActor.ortu => '/monitoring',
    _ => '/',
  };

  bool get canOpenAttendance =>
      isAdmin || auth.canReadAttendance || auth.canCreateManualAttendance;

  // Both active Binaan/Kelas APIs use manage_students OR view_students.
  bool get canOpenBinaan => isStaff &&
      (auth.can('manage_students') ||
          auth.can('view_students') ||
          auth.can('*'));

  static const PrimaryDestination _beranda =
      (path: '/', label: 'Beranda', icon: Icons.dashboard_outlined);
  static const PrimaryDestination _presensi =
      (path: '/presensi', label: 'Presensi', icon: Icons.fact_check_outlined);
  static const PrimaryDestination _tugas =
      (path: '/tugas', label: 'Tugas', icon: Icons.checklist_outlined);

  List<PrimaryDestination> get destinations => switch (actor) {
    AuthActor.siswa => const [
      _tugas,
      (path: '/belajar', label: 'Belajar', icon: Icons.auto_stories_outlined),
      (path: '/quran', label: 'Quran', icon: Icons.menu_book_outlined),
    ],
    AuthActor.ortu => const [
      (path: '/monitoring', label: 'Monitoring', icon: Icons.insights_outlined),
    ],
    AuthActor.staff when isAdmin => const [
      _beranda,
      _presensi,
      _tugas,
      (path: '/siswa', label: 'Siswa', icon: Icons.groups_outlined),
    ],
    AuthActor.staff => [
      _beranda,
      if (canOpenAttendance) _presensi,
      (path: '/verifikasi', label: 'Verifikasi', icon: Icons.verified_outlined),
      if (canOpenBinaan)
        (path: '/kelas', label: 'Binaan', icon: Icons.groups_outlined),
    ],
    null => const [_beranda],
  };

  String? redirectAuthenticated(String location) => switch (location) {
    '/login' || '/splash' => home,
    '/' when actor?.isGenerus == true => home,
    '/tugas/master' when !isAdmin => home,
    '/tugas' when isStaff && !isAdmin => '/verifikasi',
    '/verifikasi' when !isStaff => home,
    '/siswa' when !isStaff => home,
    '/kelas' when !canOpenBinaan => home,
    '/presensi' when !canOpenAttendance => home,
    '/presensi/baru' when !auth.canCreateManualAttendance =>
      canOpenAttendance ? '/presensi' : home,
    '/presensi/statistik' when !auth.canReadAttendance =>
      canOpenAttendance ? '/presensi' : home,
    '/quran/tracer' when actor == AuthActor.ortu => home,
    '/monitoring' when actor != AuthActor.ortu => home,
    '/tugas/riwayat' || '/pencapaian' when isStaff => home,
    _ => null,
  };

  String? primaryPathFor(String path) {
    if (destinations.any((destination) => destination.path == path)) {
      return path;
    }
    return switch (actor) {
      AuthActor.siswa => switch (path) {
        '/materi' || '/karakter' || '/kalender' => '/belajar',
        '/tugas/riwayat' || '/pencapaian' => '/tugas',
        _ => null,
      },
      AuthActor.ortu => '/monitoring',
      AuthActor.staff when isAdmin => switch (path) {
        '/verifikasi' => '/tugas',
        '/kelas' => '/siswa',
        _ => '/',
      },
      _ => '/',
    };
  }
}
