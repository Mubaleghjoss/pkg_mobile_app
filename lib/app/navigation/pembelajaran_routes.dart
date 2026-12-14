part of '../router.dart';

List<GoRoute> _pembelajaranRoutes() => [
  GoRoute(path: '/doa', pageBuilder: (_, state) => _slidePage(state: state, child: const DoaScreen())),
  // Game Petualangan 29 Karakter. Server hanya menyediakan halaman web
  // (`/game-29-karakter`, publik tanpa login) — tidak ada endpoint API v1
  // untuk RPG — jadi dibuka sebagai WebView in-app.
  GoRoute(
    path: '/petualangan',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: WebPageScreen(
        title: 'Petualangan',
        subtitle: '/game-29-karakter',
        url: ApiConfig.webUrl('/game-29-karakter'),
      ),
    ),
  ),
  // Pembaca materi 29 karakter (halaman penuh, di luar shell).
  GoRoute(
    path: '/karakter/:slug',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: KarakterReaderScreen(slug: state.pathParameters['slug'] ?? ''),
    ),
  ),
  GoRoute(
    path: '/materi/:id',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: _focused(state, MateriDetailScreen(id: _idOf(state))),
    ),
  ),
  GoRoute(
    path: '/quran/mushaf',
    pageBuilder: (_, state) => _slidePage(
      state: state,
      child: QcfMushafScreen(initialPage: state.extra as int?),
    ),
  ),
  GoRoute(
    path: '/quran/baca',
    pageBuilder: (_, state) =>
        _slidePage(state: state, child: const QuranLibraryScreen()),
    routes: [
      GoRoute(
        path: ':surah',
        pageBuilder: (_, state) => _slidePage(
          state: state,
          child: QuranReaderScreen(
            surahNumber: int.tryParse(state.pathParameters['surah'] ?? '') ?? 1,
            initialAyah: state.extra as int?,
          ),
        ),
      ),
    ],
  ),
  GoRoute(
    path: '/quran/baru',
    pageBuilder: (_, state) =>
        _sheetPage(child: const QuranFormScreen(), state: state),
  ),
  GoRoute(
    path: '/quran/tracer',
    pageBuilder: (_, state) =>
        _sheetPage(child: const QuranBarcodeScreen(), state: state),
  ),
  // Gamifikasi & game: Scaffold + AppBar sendiri, jadi di luar ShellRoute.
  GoRoute(
    path: '/pencapaian',
    pageBuilder: (_, state) =>
        _slidePage(child: const AchievementsHub(), state: state),
  ),
  GoRoute(
    path: '/pencapaian/pkg',
    pageBuilder: (_, state) =>
        _slidePage(child: _focused(state, const PencapaianPkgScreen()), state: state),
  ),
  GoRoute(
    path: '/poin',
    pageBuilder: (_, state) =>
        _slidePage(child: _focused(state, const PoinScreen()), state: state),
  ),
  GoRoute(
    path: '/game',
    pageBuilder: (_, state) =>
        _slidePage(child: const GameScreen(), state: state),
  ),
  GoRoute(
    path: '/arcade',
    pageBuilder: (_, state) =>
        _slidePage(child: const ArcadeScreen(), state: state),
  ),
  GoRoute(
    path: '/badge',
    pageBuilder: (_, state) =>
        _slidePage(child: const BadgeScreen(), state: state),
  ),
  // Riwayat tugas PKG (siswa & ortu) — Scaffold sendiri, di luar shell.
  GoRoute(
    path: '/tugas/riwayat',
    pageBuilder: (_, state) =>
        _slidePage(child: _focused(state, const TugasRiwayatScreen()), state: state),
  ),
];
