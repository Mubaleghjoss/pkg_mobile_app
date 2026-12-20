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
  bool get isParent => auth.isAuthenticated && actor == AuthActor.ortu;

  // Keep the shared /profil entry point while the parent tab lives in the shell.
  static const parentProfilePath = '/monitoring/profil';
  bool get isAdmin =>
      auth.isAuthenticated && StaffRole.of(auth.session) == StaffRole.admin;

  static const kelompokBinaanPath = '/kelompok-binaan';
  static const aturBinaanPath = '/atur-binaan';
  bool get canManageBinaan => isAdmin && auth.session?.isExpired == false;
  bool get canManageKelompokBinaan => canManageBinaan;

  bool get isGuru => auth.session?.isGuru == true;
  bool get canOpenKbm => auth.isAuthenticated && auth.session?.kbmRole != null &&
      (isGuru || auth.session?.isExpired == false);

  String get home => isGuru ? '/kbm' : switch (actor) {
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
      (path: '/monitoring', label: 'Anak', icon: Icons.child_care_outlined),
      (path: parentProfilePath, label: 'Profil', icon: Icons.account_circle_outlined),
    ],
    AuthActor.staff when isGuru => const [
      (path: '/kbm', label: 'Jadwal & Jurnal KBM', icon: Icons.school_outlined),
    ],
    AuthActor.staff when isAdmin => const [
      _beranda,
      _presensi,
      _tugas,
      (path: '/siswa', label: 'Siswa', icon: Icons.groups_outlined),
    ],
    // Non-admin staff share this layout without treating their raw roles as
    // aliases for teacher. Their permissions determine the available tabs.
    AuthActor.staff => [
      _beranda,
      if (canOpenAttendance) _presensi,
      // Verifikasi accepts staff tokens; the backend scopes the queue.
      (path: '/verifikasi', label: 'Verifikasi', icon: Icons.verified_outlined),
      if (canOpenBinaan)
        (path: '/kelas', label: 'Binaan', icon: Icons.groups_outlined),
    ],
    null => const [_beranda],
  };

  /// Policy for protected entry points, including direct links. Existing
  /// feature screens and the server still enforce their own API permissions.
  String? redirectAuthenticated(String location) => switch (location) {
    '/kbm' => canOpenKbm ? null : home,
    '/monitoring/kbm' => isParent && auth.session?.role == 'ortu' && auth.session?.isExpired == false ? null : home,
    _ when isGuru => home,
    '/login' || '/splash' => home,
    '/' when actor?.isGenerus == true => home,
    _ when location.startsWith('/profil/admin/') && (!isAdmin || auth.session?.isExpired != false) => home,
    '/tugas/master' when !isAdmin => home,
    kelompokBinaanPath when !canManageKelompokBinaan => home,
    aturBinaanPath when !canManageBinaan => home,
    '/tugas' when isStaff && !isAdmin => '/verifikasi',
    '/verifikasi' when !isStaff => home,
    '/siswa' when !isStaff => home,
    '/kelas' when !canOpenBinaan => home,
    '/presensi' when !canOpenAttendance => home,
    '/presensi/baru' when !auth.canCreateManualAttendance =>
      canOpenAttendance ? '/presensi' : home,
    '/presensi/statistik' when !auth.canReadAttendance =>
      canOpenAttendance ? '/presensi' : home,
    '/profil' when isParent => parentProfilePath,
    parentProfilePath when !isParent => '/profil',
    '/monitoring' when !isParent => home,
    '/chat' || '/quran/baru' || '/quran/tracer' || '/arcade' ||
    '/presensi-wajah' when isParent => home,
    _ when isParent &&
        (location.startsWith('/siswa/') || location.startsWith('/presensi/')) => home,
    '/tugas/riwayat' || '/pencapaian' when isStaff => home,
    '/pencapaian/pkg' when actor?.isGenerus != true => home,
    _ => null,
  };

  String? primaryPathFor(String path) {
    if (destinations.any((destination) => destination.path == path)) {
      return path;
    }
    return switch (actor) {
      AuthActor.siswa => switch (path) {
        '/materi' || '/karakter' || '/kalender' || '/doa' => '/belajar',
        '/tugas/riwayat' || '/pencapaian' || '/pencapaian/pkg' => '/tugas',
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
