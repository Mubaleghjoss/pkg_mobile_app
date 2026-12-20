import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';

import '../../core/api_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/storage/session_store.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/gamifikasi/presentation/streak_card.dart';
import 'navigation_policy.dart';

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
  Widget build(BuildContext context) => PkgPress(child: ListTile(
    leading: CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
      child: Icon(icon, size: 22),
    ),
    title: Text(label),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => context.push(path),
  ));
}

const kbmLink = NavigationLink(path: '/kbm', label: 'Jadwal & Jurnal KBM',
    icon: Icons.school_outlined, subtitle: 'Kegiatan belajar mengajar • 2027');

class AdminTasksHub extends StatefulWidget {
  const AdminTasksHub({super.key, this.canManageBinaan = false});

  final bool canManageBinaan;

  @override
  State<AdminTasksHub> createState() => _AdminTasksHubState();
}

class _AdminTasksHubState extends State<AdminTasksHub> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.canManageBinaan;
    final groups = {
      'Tugas & pembinaan': [
        if (admin) kbmLink,
        const NavigationLink(path: '/doa', label: 'Doa', icon: Icons.menu_book_outlined, subtitle: 'Kelola doa'),
        if (admin) const NavigationLink(path: NavigationPolicy.aturBinaanPath, label: 'Atur Binaan', icon: Icons.groups_outlined, subtitle: 'Pasangkan pamong dan generus'),
        const NavigationLink(path: '/verifikasi', label: 'Perlu Verifikasi', icon: Icons.verified_outlined, subtitle: 'Tinjau pengerjaan tugas siswa'),
        const NavigationLink(path: '/tugas/master', label: 'Master Tugas', icon: Icons.assignment_outlined, subtitle: 'Kelola daftar tugas PKG'),
      ],
      if (admin) 'Administrasi': const [
        NavigationLink(path: '/profil/admin/akun', label: 'Kelola akun', icon: Icons.manage_accounts_outlined),
        NavigationLink(path: '/admin/announcements', label: 'Kelola pengumuman', icon: Icons.campaign_outlined, subtitle: 'Siaran'),
      ],
      if (admin) 'Materi': [
        for (final group in ['PKG', 'PPG'])
          NavigationLink(path: '/profil/admin/materi?group=$group', label: 'Kelola Materi $group', icon: Icons.folder_open_outlined),
      ],
    };
    bool matches(String text) => text.toLowerCase().contains(_query);
    final web = [
      if (admin && !ApiConfig.staging)
        for (final entry in _AdminOperations._operations.entries)
          if (matches('Operasional admin Web ${entry.value}')) entry,
    ];
    final sections = <Widget>[];
    var index = 0;
    for (final group in groups.entries) {
      final links = group.value.where((item) => matches('${group.key} ${item.label} ${item.subtitle ?? ''}'));
      if (links.isEmpty) continue;
      sections.add(Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: PkgSectionTitle(group.key)));
      for (final link in links) {
        final tile = Card(margin: const EdgeInsets.only(bottom: 6), child: link);
        sections.add(index < 6 ? PkgStagger(index: index, id: link.path, child: tile) : tile);
        index++;
      }
    }
    return LayoutBuilder(builder: (_, pane) => ListView(
      key: const PageStorageKey('admin-menu'),
      padding: pkgPagePadding(pane.maxWidth, maxWidth: 760),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        TextField(
          key: const PageStorageKey('menu-search'),
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Cari menu admin', prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty ? null : IconButton(
              tooltip: 'Hapus pencarian', icon: const Icon(Icons.close),
              onPressed: () => setState(() { _search.clear(); _query = ''; }),
            ),
          ),
          onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
        ),
        ...sections,
        if (web.isNotEmpty) _AdminOperations(web),
        if (sections.isEmpty && web.isEmpty) const ListTile(title: Text('Menu tidak ditemukan.')),
      ],
    ));
  }
}

class _AdminOperations extends StatelessWidget {
  const _AdminOperations(this.entries);
  final List<MapEntry<String, String>> entries;

  static const _browser = MethodChannel('pkgenerus/admin-browser');
  static const _operations = {
    'attendance': 'Kelola jadwal presensi',
    'agenda': 'Kelola agenda kalender',
    'student-qr': 'Cetak QR siswa massal',
    'rpp': 'Publikasi RPP dari materi',
    'quran': 'Entri dan verifikasi bacaan Quran',
  };

  Future<void> _open(BuildContext context, String key) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _browser.invokeMethod<void>('openOperation', {
        'url': ApiConfig.webUrl('/mobile/admin/operations/$key'),
      });
    } on PlatformException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message ?? 'Browser gagal dibuka.')));
    } on MissingPluginException {
      messenger.showSnackBar(const SnackBar(content: Text('Gunakan aplikasi Android untuk membuka portal.')));
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    const SizedBox(height: 16),
    const Divider(),
    if (!ApiConfig.staging) const ListTile(
      leading: Icon(Icons.language_outlined),
      title: Text('Operasional admin · Web'),
      subtitle: Text('Terbuka di browser. Masuk dengan akun admin dan keluar setelah selesai.'),
    ),
    if (!ApiConfig.staging) for (final entry in entries)
      Card(child: ListTile(
        title: Text(entry.value),
        trailing: const Icon(Icons.open_in_browser),
        onTap: () => _open(context, entry.key),
      )),
  ]);
}

class LearningHub extends ConsumerWidget {
  const LearningHub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actor = ref.watch(authControllerProvider).session?.actor;
    return NavigationHub(links: [
      if (NavigationPolicy(ref.watch(authControllerProvider)).canOpenKbm) kbmLink,
      const NavigationLink(path: '/doa', label: 'Doa', icon: Icons.menu_book_outlined),
      const NavigationLink(
        path: '/materi?group=PKG', label: 'Materi PKG', icon: Icons.folder_open_outlined,
      ),
      const NavigationLink(
        path: '/materi?group=PPG', label: 'Materi PPG', icon: Icons.folder_open_outlined,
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
    final auth = ref.watch(authControllerProvider);
    final actor = auth.session?.actor;
    final isStudent = actor == AuthActor.siswa;
    return Scaffold(
      appBar: AppBar(title: const Text('Pencapaian')),
      body: SafeArea(
        child: NavigationHub(
          footer: auth.isAuthenticated && actor?.isGenerus == true
              ? StreakCard(judul: isStudent ? 'Streak harian' : 'Streak anak')
              : null,
          links: [
            const NavigationLink(
              path: '/pencapaian/pkg',
              label: 'Pencapaian PKG',
              icon: Icons.fact_check_outlined,
              subtitle: 'Catatan presensi dan bukti 29 Karakter Luhur',
            ),
            const NavigationLink(
              path: '/poin',
              label: 'Poin',
              icon: Icons.leaderboard_outlined,
            ),
            const NavigationLink(
              path: '/badge',
              label: 'Badge',
              icon: Icons.emoji_events_outlined,
            ),
            NavigationLink(
              path: '/game',
              label: isStudent ? 'Game' : 'Papan skor',
              icon: Icons.sports_esports_outlined,
            ),
            if (isStudent)
              const NavigationLink(
                path: '/arcade',
                label: 'Arcade',
                icon: Icons.timer_outlined,
              ),
            const NavigationLink(
              path: '/petualangan',
              label: 'Petualangan',
              icon: Icons.explore_outlined,
            ),
          ],
        ),
      ),
    );
  }
}

class NavigationHub extends StatelessWidget {
  const NavigationHub({super.key, required this.links, this.footer, this.header});

  final Widget? header;

  final List<NavigationLink> links;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, pane) => ListView(
      padding: pkgPagePadding(pane.maxWidth, maxWidth: 760),
      children: [
        if (header != null) ...[header!, const SizedBox(height: 16)],
        for (final link in links)
          Card(
            clipBehavior: Clip.antiAlias,
            margin: const EdgeInsets.only(bottom: 10),
            child: link,
          ),
        ?footer,
      ],
    ),
  );
}
