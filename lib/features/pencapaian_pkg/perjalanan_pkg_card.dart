import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/storage/session_store.dart';
import 'pencapaian_pkg.dart';

class PerjalananPkgCard extends ConsumerWidget {
  const PerjalananPkgCard({super.key, required this.session});

  final AuthSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pencapaianPkgProvider(session);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Perjalanan PKG', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            ref.watch(provider).when(
              skipLoadingOnRefresh: false,
              loading: () => const LinearProgressIndicator(
                semanticsLabel: 'Memuat perjalanan PKG',
              ),
              error: (error, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(error is PencapaianPkgException
                      ? error.message
                      : 'Gagal memuat perjalanan PKG.'),
                  TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AttendanceMetric(presensi: data.presensi),
                  const Divider(height: 24),
                  _VerifiedCharacterMetric(karakter: data.karakter),
                  const SizedBox(height: 12),
                  Text(
                    _contextMessage(data.karakter),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.push('/pencapaian/pkg'),
              child: const Text('Lihat rekap'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttendanceMetric extends StatelessWidget {
  const _AttendanceMetric({required this.presensi});

  final PresensiPkg presensi;

  @override
  Widget build(BuildContext context) {
    const title = 'Komposisi kehadiran';
    const scope = 'Dari semua presensi, bukan khusus kegiatan PKG.';
    const empty = 'Belum ada catatan hadir atau terlambat.';
    final hadir = presensi.statusTercatat['hadir']!;
    final terlambat = presensi.statusTercatat['terlambat']!;
    final hasRecords = hadir > 0 || terlambat > 0;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$title. $scope',
      value: 'Hadir: $hadir. Terlambat: $terlambat.'
          '${hasRecords ? '' : ' $empty'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          ClipRRect(
            key: const ValueKey('attendance-composition-bar'),
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: ColoredBox(
                color: colors.surfaceContainerHighest,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hadir > 0)
                      Expanded(
                        flex: hadir,
                        child: ColoredBox(color: colors.primary),
                      ),
                    if (terlambat > 0)
                      Expanded(
                        flex: terlambat,
                        child: ColoredBox(color: colors.tertiary),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _AttendanceLegend(label: 'Hadir: $hadir', color: colors.primary),
              _AttendanceLegend(
                label: 'Terlambat: $terlambat',
                color: colors.tertiary,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hasRecords ? scope : '$empty $scope',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _AttendanceLegend extends StatelessWidget {
  const _AttendanceLegend({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(dimension: 8, child: ColoredBox(color: color)),
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}

class _VerifiedCharacterMetric extends StatelessWidget {
  const _VerifiedCharacterMetric({required this.karakter});

  final CakupanKarakter karakter;

  @override
  Widget build(BuildContext context) {
    const title = 'Karakter dengan pengajuan terverifikasi';
    const empty = 'Katalog karakter belum tersedia.';
    final verified = karakter.denganBukti;
    final total = karakter.total;
    final progress = total == 0 ? 0.0 : (verified / total).clamp(0.0, 1.0);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: title,
      value: total == 0 ? empty : '$verified dari $total karakter.',
      child: Row(
        children: [
          SizedBox.square(
            dimension: 48,
            child: CircularProgressIndicator(
              value: progress,
              color: colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
              strokeWidth: 5,
              strokeCap: StrokeCap.butt,
              trackGap: 0,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (total == 0)
                  Text(empty, style: theme.textTheme.bodySmall)
                else
                  Text(
                    '$verified/$total karakter',
                    style: theme.textTheme.titleMedium,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _contextMessage(CakupanKarakter karakter) {
  if (karakter.items.any((item) => item.menunggu > 0)) {
    return 'Ada pengajuan menunggu verifikasi. Cek statusnya di rekap.';
  }
  if (karakter.terpetakan == 0) {
    return 'Belum ada tugas terpetakan ke karakter. Lihat katalog di rekap.';
  }
  // Mapping counts do not tell us which tasks are available to this actor now.
  return karakter.denganBukti > 0
      ? 'Lihat karakter yang sudah memiliki pengajuan terverifikasi di rekap.'
      : 'Belum ada pengajuan terverifikasi. Cek pemetaan karakter di rekap.';
}
