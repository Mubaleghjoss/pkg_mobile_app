import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_hubs.dart';
import '../../../app/navigation/navigation_policy.dart';
import '../../../app/providers.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../auth/application/auth_controller.dart';
import '../data/dashboard_repository.dart';

final dashboardStatsProvider = FutureProvider<DashboardStats>((ref) async {
  final result = await ref.watch(dashboardRepositoryProvider).stats();
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat dashboard');
  }
  return result.data!;
});

final recentActivitiesProvider =
    FutureProvider<List<RecentActivity>>((ref) async {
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
    final stats = ref.watch(dashboardStatsProvider);
    final activities = ref.watch(recentActivitiesProvider);
    final auth = ref.watch(authControllerProvider);
    final session = auth.session;
    final navigation = NavigationPolicy(auth);
    final colors = Theme.of(context).colorScheme;
    final name = session?.displayName?.trim();

    return RefreshIndicator(
      onRefresh: () async {
        try {
          await Future.wait([
            ref.refresh(dashboardStatsProvider.future),
            ref.refresh(recentActivitiesProvider.future),
          ]);
        } catch (_) {
          // Each section renders its provider's error with its own retry action.
        }
      },
      child: LayoutBuilder(builder: (context, pane) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: pkgPagePadding(pane.maxWidth),
        children: [
          PkgHero(
            title: 'Halo, ${name != null && name.isNotEmpty ? name : session?.username ?? 'pengguna'}',
            subtitle: 'Peran: ${session?.role ?? '-'} · ${session?.permissions.length ?? 0} izin',
          ),
          const SizedBox(height: 24),
          const PkgSectionTitle('Ringkasan presensi', icon: Icons.fact_check_outlined),
          const SizedBox(height: 12),
          stats.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => ErrorPanel(
              message: '$e',
              onRetry: () => ref.invalidate(dashboardStatsProvider),
            ),
            data: (d) => PkgGrid(
              maxColumns: pane.maxWidth >= 700 ? 4 : 2,
              minWidth: 136,
              children: [
                StatCard(
                  label: 'Total siswa',
                  value: '${d.totalStudents}',
                  icon: Icons.groups_outlined,
                ),
                StatCard(
                  label: 'Hadir hari ini',
                  value: '${d.presentToday}',
                  icon: Icons.check_circle_outline,
                  color: colors.primary,
                ),
                StatCard(
                  label: 'Tidak hadir',
                  value: '${d.absentToday}',
                  icon: Icons.cancel_outlined,
                  color: colors.error,
                ),
                StatCard(
                  label: 'Terlambat',
                  value: '${d.lateToday}',
                  icon: Icons.schedule_outlined,
                  color: colors.tertiary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const PkgSectionTitle('Pembinaan', icon: Icons.school_outlined),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (!navigation.canOpenAttendance)
                  const NavigationLink(
                    path: '/scan-qr',
                    label: 'Scan QR presensi',
                    icon: Icons.qr_code_scanner_outlined,
                  ),
                const NavigationLink(
                  path: '/belajar',
                  label: 'Belajar & agenda',
                  icon: Icons.auto_stories_outlined,
                ),
                const NavigationLink(
                  path: '/quran/tracer',
                  label: 'Tracer Quran',
                  icon: Icons.qr_code_scanner_outlined,
                ),
                if (navigation.isAdmin && navigation.canOpenBinaan)
                  const NavigationLink(
                    path: '/kelas',
                    label: 'Binaan & Kelas',
                    icon: Icons.class_outlined,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const PkgSectionTitle('Aktivitas terbaru', icon: Icons.history),
          const SizedBox(height: 8),
          activities.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorPanel(
              message: '$e',
              onRetry: () => ref.invalidate(recentActivitiesProvider),
            ),
            data: (items) => items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('Belum ada aktivitas.')),
                  )
                : Column(
                    children: items
                        .map(
                          (a) => ListTile(
                            leading: const Icon(Icons.history),
                            title: Text('${a.studentName} ${a.action}'),
                            subtitle: Text(a.time),
                            dense: true,
                          ),
                        )
                        .toList(growable: false),
                  ),
          ),
        ],
      )),
    );
  }
}
