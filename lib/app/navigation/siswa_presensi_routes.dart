part of '../router.dart';

// Di luar ShellRoute: layar ini punya Scaffold + AppBar sendiri sehingga
// tampil sebagai halaman penuh dengan tombol back, bukan tab.
List<GoRoute> _siswaPresensiRoutes() => [
  GoRoute(
    path: '/siswa/baru',
    pageBuilder: (_, state) =>
        _sheetPage(child: const SiswaFormScreen(), state: state),
  ),
  GoRoute(
    path: '/siswa/:id',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: SiswaDetailScreen(id: _idOf(state)),
    ),
  ),
  GoRoute(
    path: '/siswa/:id/edit',
    pageBuilder: (_, state) => _sheetPage(
      state: state,
      child: SiswaFormScreen(id: _idOf(state)),
    ),
  ),
  GoRoute(
    path: '/siswa/:id/qr',
    pageBuilder: (_, state) => _sheetPage(
      state: state,
      child: SiswaQrScreen(id: _idOf(state)),
    ),
  ),
  GoRoute(
    path: '/presensi/baru',
    pageBuilder: (_, state) =>
        _sheetPage(child: const PresensiFormScreen(), state: state),
  ),
  GoRoute(
    path: '/presensi/statistik',
    pageBuilder: (_, state) =>
        _slidePage(child: const PresensiStatistikScreen(), state: state),
  ),
  GoRoute(
    path: '/presensi/:id/edit',
    pageBuilder: (_, state) => _sheetPage(
      state: state,
      child: PresensiFormScreen(id: _idOf(state)),
    ),
  ),
  GoRoute(
    path: '/scan-qr',
    pageBuilder: (_, state) =>
        _sheetPage(child: const ScanQrScreen(), state: state),
  ),
  GoRoute(
    path: '/presensi-wajah',
    pageBuilder: (_, state) =>
        _slidePage(child: _focused(state, const FaceAttendanceScreen()), state: state),
  ),
];
