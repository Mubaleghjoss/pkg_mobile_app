part of '../router.dart';

List<GoRoute> _profilServerRoutes() => [
  GoRoute(
    path: '/profil/admin/akun',
    pageBuilder: (_, state) =>
        _slidePage(child: const AdminAccountsScreen(), state: state),
  ),
  GoRoute(
    path: '/profil/admin/materi',
    pageBuilder: (_, state) => _slidePage(
      child: AdminMateriScreen(group: state.uri.queryParameters['group'] == 'PPG' ? 'PPG' : 'PKG'),
      state: state,
    ),
  ),
  GoRoute(
    path: '/profil',
    pageBuilder: (_, state) =>
        _slidePage(child: const ProfilScreen(), state: state),
  ),
  GoRoute(
    path: '/profil/password',
    pageBuilder: (_, state) =>
        _sheetPage(child: const ChangePasswordScreen(), state: state),
  ),
  GoRoute(
    path: '/fitur-server',
    pageBuilder: (_, state) =>
        _slidePage(child: const ServerFeaturesScreen(), state: state),
  ),
  // Detail satu fitur server: daftar aksi yang benar-benar membuka fitur
  // (layar aplikasi, halaman web ber-sesi, atau halaman web publik).
  GoRoute(
    path: '/fitur-server/:kode',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: ServerFeatureDetailScreen(
        kode: state.pathParameters['kode'] ?? '',
      ),
    ),
  ),
];
