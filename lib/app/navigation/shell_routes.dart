part of '../router.dart';

ShellRoute _shellRoute() => ShellRoute(
  builder: (context, state, child) => AppUpdateCoordinator(
    child: HomeShell(state: state, child: child),
  ),
  routes: [
    GoRoute(path: '/', builder: (_, _) => const DashboardScreen()),
    GoRoute(path: '/siswa', builder: (_, _) => const SiswaScreen()),
    GoRoute(path: '/presensi', builder: (_, _) => const PresensiScreen()),
    GoRoute(path: '/kelas', builder: (_, _) => const KelasScreen()),
    GoRoute(path: '/karakter', builder: (_, _) => const KarakterScreen()),
    GoRoute(path: '/materi', builder: (_, _) => const MateriScreen()),
    GoRoute(path: '/kalender', builder: (_, _) => const CalendarScreen()),
    GoRoute(path: '/tugas', builder: (_, _) => const _TasksDestination()),
    GoRoute(path: '/belajar', builder: (_, _) => const LearningHub()),
    GoRoute(path: '/quran', builder: (_, _) => const QuranScreen()),
    // Pamong/admin: antrean verifikasi tugas PKG siswa binaan.
    GoRoute(path: '/verifikasi', builder: (_, _) => const VerifikasiScreen()),
    // Orang tua: dasbor monitoring anak (read-only).
    GoRoute(
      path: '/monitoring',
      builder: (_, _) => const OrtuMonitoringScreen(),
    ),
  ],
);

class _TasksDestination extends ConsumerWidget {
  const _TasksDestination();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    return NavigationPolicy(auth).isAdmin
        ? const AdminTasksHub()
        : const TugasScreen();
  }
}
