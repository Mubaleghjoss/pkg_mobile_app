part of '../router.dart';

ShellRoute _shellRoute() => ShellRoute(
  builder: (context, state, child) => AppUpdateCoordinator(
    child: HomeShell(state: state, child: child),
  ),
  routes: [
    GoRoute(path: '/', builder: (_, _) => const DashboardScreen()),
    GoRoute(path: '/siswa', builder: (_, _) => const SiswaScreen()),
    GoRoute(path: '/presensi', builder: (_, state) => _focused(state, const PresensiScreen())),
    GoRoute(path: '/kelas', builder: (_, _) => const KelasScreen()),
    GoRoute(path: '/karakter', builder: (_, _) => const KarakterScreen()),
    GoRoute(path: '/materi', builder: (_, state) {
      final group = state.uri.queryParameters['group'];
      return MateriScreen(key: ValueKey(group), group: group == 'PKG' || group == 'PPG' ? group : null);
    }),
    GoRoute(path: '/kalender', builder: (_, state) => _focused(state, const _CalendarDestination())),
    GoRoute(path: '/chat', builder: (_, state) {
      final thread = state.uri.queryParameters['thread'];
      return thread == null ? const ChatScreen() : _ThreadDestination(thread: thread);
    }),
    GoRoute(
      path: '/tugas',
      builder: (_, state) => _focused(state, const _TasksDestination()),
    ),
    GoRoute(path: '/belajar', builder: (_, _) => const LearningHub()),
    GoRoute(path: '/quran', builder: (_, _) => const QuranScreen()),
    // Pamong/admin: antrean verifikasi tugas PKG siswa binaan.
    GoRoute(path: '/verifikasi', builder: (_, state) => _focused(state, const VerifikasiScreen())),
    // Orang tua: dasbor monitoring anak (read-only).
    GoRoute(
      path: '/monitoring',
      builder: (_, state) => _focused(state, const OrtuMonitoringScreen()),
    ),
    GoRoute(
      path: NavigationPolicy.parentProfilePath,
      builder: (_, _) => const ProfilScreen(inParentShell: true),
    ),
  ],
);

class _ThreadDestination extends ConsumerWidget {
  const _ThreadDestination({required this.thread});
  final String thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(chatContactsProvider);
    if (contacts.isLoading) return const Center(child: CircularProgressIndicator());
    if (contacts.hasError || contacts.value?.any((c) => '${c.type}:${c.id}' == thread) != true) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Percakapan tidak tersedia.'),
        TextButton(onPressed: () => ref.invalidate(chatContactsProvider), child: const Text('Coba lagi')),
        TextButton(onPressed: () => context.go('/chat'), child: const Text('Daftar kontak')),
        TextButton(onPressed: () => context.push('/notifications'), child: const Text('Notifikasi')),
      ]));
    }
    return ChatScreen(thread: thread);
  }
}

class _CalendarDestination extends StatelessWidget {
  const _CalendarDestination();

  @override
  Widget build(BuildContext context) {
    final message = switch (NotificationFocus.maybeOf(context)?.type) {
      'teaching_period' => 'Jadwal mengajar • Lihat rincian penugasan di portal PKG.',
      'attendance_schedule' => 'Jadwal presensi • Lihat jam presensi di portal PKG.',
      _ => null,
    };
    if (message == null) return const CalendarScreen();
    return Column(children: [
      ListTile(leading: const Icon(Icons.event_outlined), title: Text(message)),
      const Expanded(child: CalendarScreen()),
    ]);
  }
}

class _TasksDestination extends ConsumerWidget {
  const _TasksDestination();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = NavigationPolicy(ref.watch(authControllerProvider));
    return policy.isAdmin
        ? AdminTasksHub(canManageBinaan: policy.canManageBinaan)
        : const TugasScreen();
  }
}
