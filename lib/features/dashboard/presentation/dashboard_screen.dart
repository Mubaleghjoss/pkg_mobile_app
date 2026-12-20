import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';

import '../../../app/navigation/navigation_hubs.dart';
import '../../../app/navigation/navigation_policy.dart';
import '../../../app/providers.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../auth/application/auth_controller.dart';
import '../../presensi/application/presensi_access.dart';
import '../data/dashboard_repository.dart';

void _requireStaff(Ref ref) {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isPresensiStaff || auth.session?.isExpired != false) {
    throw StateError('Sesi staf tidak aktif.');
  }
}

final dashboardStatsProvider = FutureProvider<DashboardStats>((ref) async {
  _requireStaff(ref);
  final result = await ref.watch(dashboardRepositoryProvider).stats();
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat dashboard');
  }
  return result.data!;
});

final recentActivitiesProvider = FutureProvider<List<RecentActivity>>((ref) async {
  _requireStaff(ref);
  final result = await ref.watch(dashboardRepositoryProvider).recentActivities();
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat aktivitas');
  }
  return result.data!;
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final session = auth.session;
    final policy = NavigationPolicy(auth);
    final admin = policy.canManageBinaan;
    final name = session?.displayName?.trim() ?? '';
    final role = switch (StaffRole.of(session)) {
      StaffRole.admin => 'Admin',
      StaffRole.pamong => 'Pamong',
      StaffRole.pkgManager => 'Pengelola PKG',
      StaffRole.guru => 'Guru',
      _ => 'Staf',
    };
    final stats = ref.watch(dashboardStatsProvider);
    final activities = ref.watch(recentActivitiesProvider);
    final d = auth.canReadAttendance ? stats.asData?.value : null;
    final review = d != null && (d.absentToday > 0 || d.lateToday > 0);
    final colors = Theme.of(context).colorScheme;
    final actions = <PrimaryDestination>[
      if (admin) ...[
        (path: NavigationPolicy.aturBinaanPath, label: 'Binaan', icon: Icons.groups_outlined),
        (path: '/tugas', label: 'Tugas', icon: Icons.assignment_outlined),
        (path: '/admin/announcements', label: 'Siaran', icon: Icons.campaign_outlined),
        (path: '/profil/admin/materi?group=PKG', label: 'Materi', icon: Icons.folder_outlined),
      ] else ...[
        (path: '/verifikasi', label: 'Verifikasi', icon: Icons.verified_outlined),
        if (auth.canCreateManualAttendance)
          (path: '/presensi/baru', label: 'Catat', icon: Icons.edit_calendar_outlined),
        (path: '/scan-qr', label: 'Scan QR', icon: Icons.qr_code_scanner),
        if (policy.canOpenBinaan)
          (path: '/kelas', label: 'Binaan', icon: Icons.groups_outlined),
        (path: '/kalender', label: 'Agenda', icon: Icons.calendar_month_outlined),
      ],
    ];
    final shortcuts = PkgGrid(
      key: ValueKey(role), minWidth: 72, maxColumns: actions.length,
      children: [for (final item in actions) _Shortcut(key: ValueKey(item.path), item: item)],
    );
    return PkgRefresh(
      onRefresh: () async {
        try {
          await Future.wait([
            ref.refresh(dashboardStatsProvider.future),
            ref.refresh(recentActivitiesProvider.future),
          ]);
        } catch (_) {
          // Each section has an independent retry.
        }
      },
      child: LayoutBuilder(builder: (context, pane) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: pkgPagePadding(pane.maxWidth),
        children: [
          Text('$role · ${MaterialLocalizations.of(context).formatFullDate(DateTime.now())}',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: colors.primary)),
          Text('Halo, ${name.isEmpty ? session?.username ?? 'pengguna' : name}',
              style: Theme.of(context).textTheme.titleLarge),
          if (!admin && policy.canOpenKbm) const Card(child: kbmLink),
          if (!policy.isAdmin && policy.isStaff) ...[
            const _Heading('Aksi hari ini'), shortcuts,
          ],
          const _Heading('Ringkasan presensi'),
          stats.when(
            loading: () => const PkgSkeleton(height: 100),
            error: (e, _) => ErrorPanel(message: '$e', onRetry: () => ref.invalidate(dashboardStatsProvider)),
            data: (d) => PkgGrid(
              key: const ValueKey('attendance'), minWidth: 128,
              maxColumns: pane.maxWidth >= 700 ? 4 : 2,
              children: [
                _Metric('Total siswa', d.totalStudents, Icons.groups_outlined, colors.secondary),
                _Metric('Hadir hari ini', d.presentToday, Icons.check_circle_outline, colors.primary),
                _Metric('Tidak hadir', d.absentToday, Icons.cancel_outlined, colors.error),
                _Metric('Terlambat', d.lateToday, Icons.schedule_outlined, colors.tertiary),
              ],
            ),
          ),
          if (admin) ...[const _Heading('Akses cepat'), shortcuts, const Card(child: kbmLink)],
          if (admin || review) ...[
            const _Heading('Perlu perhatian'),
            Card(margin: EdgeInsets.zero, child: Column(children: [
              if (review)
                NavigationLink(path: '/presensi', label: 'Tinjau presensi', icon: Icons.schedule,
                    subtitle: '${d.absentToday} tidak hadir · ${d.lateToday} terlambat'),
              if (admin) const NavigationLink(path: '/verifikasi', label: 'Tinjau verifikasi tugas', icon: Icons.verified_outlined),
            ])),
          ],
          const _Heading('Aktivitas terbaru'),
          activities.when(
            loading: () => const PkgSkeleton(height: 84),
            error: (e, _) => ErrorPanel(message: '$e', onRetry: () => ref.invalidate(recentActivitiesProvider)),
            data: (items) => items.isEmpty
                ? const Text('Belum ada aktivitas.')
                : Card(margin: EdgeInsets.zero, child: Column(children: [
                    for (final a in items) ListTile(
                      leading: const Icon(Icons.history), dense: true,
                      title: Text('${a.studentName} ${a.action}'), subtitle: Text(a.time),
                    ),
                  ])),
          ),
          const _Heading('Pembinaan'),
          Card(margin: EdgeInsets.zero, child: Column(children: [
            const NavigationLink(path: '/belajar', label: 'Belajar & agenda', icon: Icons.auto_stories_outlined),
            const NavigationLink(path: '/quran/tracer', label: 'Tracer Quran', icon: Icons.qr_code_scanner_outlined),
            if (admin && policy.canOpenBinaan)
              const NavigationLink(path: '/kelas', label: 'Binaan & Kelas', icon: Icons.class_outlined),
          ])),
        ],
      )),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8), child: PkgSectionTitle(title),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.count, this.icon, this.color);
  final String label;
  final int count;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
          Icon(icon, size: 20, color: color),
          PkgRollingNumber(count, style: Theme.of(context).textTheme.titleLarge),
        ]),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    )),
  );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({super.key, required this.item});
  final PrimaryDestination item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PkgPress(child: Material(
      color: colors.primaryContainer, borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(item.path),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3), child: Column(children: [
          Icon(item.icon, color: colors.onPrimaryContainer),
          const SizedBox(height: 4),
          Text(item.label, textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: colors.onPrimaryContainer)),
        ])),
      ),
    ));
  }
}
