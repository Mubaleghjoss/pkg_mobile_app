part of '../router.dart';

// Keep offsets outside the transient ModalRoute buckets, but never across logins.
final _tabStorage = Provider.autoDispose<PageStorageBucket>((ref) {
  ref.watch(authControllerProvider.select((auth) => auth.session));
  return PageStorageBucket();
});

Widget _tab(GoRouterState state, Widget child) {
  if (state.uri.hasQuery) return _focused(state, child);
  return Consumer(builder: (_, ref, _) => PageStorage(
    bucket: ref.watch(_tabStorage),
    child: KeyedSubtree(key: PageStorageKey(state.uri.path), child: child),
  ));
}

ShellRoute _shellRoute() => ShellRoute(
  builder: (context, state, child) => Consumer(builder: (_, ref, _) {
    ref.watch(_tabStorage);
    return AppUpdateCoordinator(child: HomeShell(state: state, child: child));
  }),
  routes: [
    GoRoute(path: '/', builder: (_, state) => _tab(state, const DashboardScreen())),
    GoRoute(path: '/siswa', builder: (_, state) => _tab(state, const SiswaScreen())),
    GoRoute(path: '/presensi', builder: (_, state) => _tab(state, const PresensiScreen())),
    GoRoute(path: '/kelas', builder: (_, state) => _tab(state, const KelasScreen())),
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
      builder: (_, state) => _tab(state, const _TasksDestination()),
    ),
    GoRoute(path: '/belajar', builder: (_, state) => _tab(state, const LearningHub())),
    GoRoute(path: '/quran', builder: (_, state) => _tab(state, const QuranScreen())),
    // Pamong/admin: antrean verifikasi tugas PKG siswa binaan.
    GoRoute(path: '/verifikasi', builder: (_, state) => _tab(state, const VerifikasiScreen())),
    // Orang tua: dasbor monitoring anak (read-only).
    GoRoute(
      path: '/monitoring',
      builder: (_, state) => _tab(state, const OrtuMonitoringScreen()),
    ),
    GoRoute(
      path: NavigationPolicy.parentProfilePath,
      builder: (_, state) => _tab(state, const ProfilScreen(inParentShell: true)),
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
