import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/storage/session_store.dart';
import '../../features/auth/application/auth_controller.dart';

class NavigationLink extends StatelessWidget {
  const NavigationLink({
    super.key,
    required this.path,
    required this.label,
    required this.icon,
    this.subtitle,
  });

  final String path;
  final String label;
  final IconData icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => context.push(path),
  );
}

class AdminTasksHub extends StatelessWidget {
  const AdminTasksHub({super.key});

  @override
  Widget build(BuildContext context) => const NavigationHub(links: [
    NavigationLink(
      path: '/verifikasi',
      label: 'Perlu Verifikasi',
      icon: Icons.verified_outlined,
      subtitle: 'Tinjau pengerjaan tugas siswa',
    ),
    NavigationLink(
      path: '/tugas/master',
      label: 'Master Tugas',
      icon: Icons.assignment_outlined,
      subtitle: 'Kelola daftar tugas PKG',
    ),
  ]);
}

class LearningHub extends ConsumerWidget {
  const LearningHub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actor = ref.watch(authControllerProvider).session?.actor;
    return NavigationHub(links: [
      const NavigationLink(
        path: '/materi', label: 'Materi', icon: Icons.folder_open_outlined,
      ),
      const NavigationLink(
        path: '/karakter', label: 'Karakter', icon: Icons.auto_stories_outlined,
      ),
      if (actor != AuthActor.ortu)
        const NavigationLink(
          path: '/kalender', label: 'Kalender', icon: Icons.calendar_month_outlined,
        ),
      if (actor == AuthActor.staff)
        const NavigationLink(
          path: '/petualangan', label: 'Petualangan', icon: Icons.explore_outlined,
        ),
    ]);
  }
}

class AchievementsHub extends ConsumerWidget {
  const AchievementsHub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isStudent =
        ref.watch(authControllerProvider).session?.actor == AuthActor.siswa;
    return Scaffold(
      appBar: AppBar(title: const Text('Pencapaian')),
      body: SafeArea(
        child: NavigationHub(links: [
          const NavigationLink(
            path: '/poin', label: 'Poin', icon: Icons.leaderboard_outlined,
          ),
          const NavigationLink(
            path: '/badge', label: 'Badge', icon: Icons.emoji_events_outlined,
          ),
          NavigationLink(
            path: '/game',
            label: isStudent ? 'Game' : 'Papan skor',
            icon: Icons.sports_esports_outlined,
          ),
          if (isStudent)
            const NavigationLink(
              path: '/arcade', label: 'Arcade', icon: Icons.timer_outlined,
            ),
          const NavigationLink(
            path: '/petualangan',
            label: 'Petualangan',
            icon: Icons.explore_outlined,
          ),
        ]),
      ),
    );
  }
}

class NavigationHub extends StatelessWidget {
  const NavigationHub({super.key, required this.links});

  final List<NavigationLink> links;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [for (final link in links) Card(child: link)],
  );
}
