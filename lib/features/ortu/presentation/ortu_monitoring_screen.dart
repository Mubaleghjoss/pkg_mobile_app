import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/navigation/navigation_hubs.dart';
import '../../../app/navigation/notification_focus.dart';
import '../../../shared/widgets/schedule_focus.dart';
import '../../../app/providers.dart';
import '../../../core/storage/session_store.dart';
import '../../auth/application/auth_controller.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../data/ortu_models.dart';
import '../data/ortu_repository.dart';

final _parentSessionProvider = Provider<AuthSession?>((ref) {
  final auth = ref.watch(authControllerProvider);
  return auth.isAuthenticated && auth.session?.actor == AuthActor.ortu && auth.session?.isExpired == false
      ? auth.session
      : null;
});

OrtuRepository _parentRepository(Ref ref) {
  // Invalidate all cached monitoring data whenever the active session changes.
  if (ref.watch(_parentSessionProvider) == null) {
    throw StateError('Ringkasan anak hanya tersedia untuk akun orang tua.');
  }
  return ref.watch(ortuRepositoryProvider);
}

const _previewCount = 8;

final ortuRingkasanProvider = FutureProvider<OrtuRingkasan>((ref) async {
  final r = await _parentRepository(ref).ringkasan();
  if (!r.ok || r.data == null) {
    throw Exception(r.error ?? 'Gagal memuat ringkasan');
  }
  return r.data!;
});

final ortuTugasProvider = FutureProvider<OrtuTugasHalaman>((ref) async {
  final r = await _parentRepository(ref).tugas(perPage: _previewCount);
  if (!r.ok || r.data == null) {
    throw Exception(r.error ?? 'Gagal memuat tugas anak');
  }
  return r.data!;
});

final ortuPresensiProvider = FutureProvider<OrtuPresensiHalaman>((ref) async {
  final r = await _parentRepository(ref).presensi(perPage: _previewCount);
  if (!r.ok || r.data == null) {
    throw Exception(r.error ?? 'Gagal memuat presensi anak');
  }
  return r.data!;
});

/// Dasbor monitoring orang tua: satu layar, tiga bagian (tugas, presensi,
/// Quran) yang semuanya read-only. Orang tua tidak bisa mengerjakan tugas —
/// backend menolak dengan `ORTU_READ_ONLY`. Tautan membuka layar pantauan.
class OrtuMonitoringScreen extends ConsumerWidget {
  const OrtuMonitoringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(_parentSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final async = ref.watch(ortuRingkasanProvider);

    final focus = NotificationFocus.maybeOf(context);
    final attendance = focus?.type == 'attendance_record' || focus?.type == 'attendance_schedule';
    return ScheduleFocus(child: PkgRefresh(
      key: ObjectKey(session),
      onRefresh: () async {
        final hadSummary = async.hasValue;
        await Future.wait([
          _refresh(() => ref.refresh(ortuRingkasanProvider.future)),
          if (hadSummary) ...[
            _refresh(() => ref.refresh(ortuTugasProvider.future)),
            _refresh(() => ref.refresh(ortuPresensiProvider.future)),
          ],
        ]);
      },
      child: async.when(
        loading: () => const Padding(padding: EdgeInsets.all(16), child: PkgSkeleton(height: 136)),
        error: (e, _) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 80),
            ErrorPanel(
              message: '$e'.replaceFirst('Exception: ', ''),
              onRetry: () => ref.invalidate(ortuRingkasanProvider),
            ),
          ],
        ),
        data: (r) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                _kartuAnak(context, r.siswa),
                if (attendance) ...[
                  _sectionHeading(context, 'Presensi anak'),
                  _bagianPresensi(context, r.presensi),
                  _riwayatPresensi(context, ref),
                ],
                _sectionHeading(context, 'Ringkasan progres'),
                if (session.role == 'ortu') const Card(child: NavigationLink(
                  path: '/monitoring/kbm', label: 'Laporan KBM anak', icon: Icons.insights_outlined,
                )),
                const Card(child: NavigationLink(
                  path: '/kalender', label: 'Agenda anak', icon: Icons.calendar_month_outlined,
                )),
                PkgGrid(key: const ValueKey('monitoring'), minWidth: 288, maxColumns: 2, children: [
                  _bagianTugas(context, r.tugas),
                  _bagianQuran(context, r.quran),
                ]),
                if (!attendance) _bagianPresensi(context, r.presensi),
                _sectionHeading(context, 'Lihat detail anak'),
                const _ParentLinks(),
                _sectionHeading(context, 'Aktivitas terbaru'),
                _daftarTugasTerbaru(context, ref),
                if (!attendance) _riwayatPresensi(context, ref),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  // Errors are presented by each provider's AsyncValue instead of the refresh
  // gesture throwing an uncaught exception.
  Future<void> _refresh<T>(Future<T> Function() reload) async {
    try {
      await reload();
    } catch (_) {}
  }

  Widget _sectionHeading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  Widget _kartuAnak(BuildContext context, OrtuSiswaInfo s) {
    return PkgHero(
      leading: Text(
        'Mode orang tua — hanya memantau',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white),
      ),
      title: s.nama,
      subtitle: 'NIS ${s.nis}${s.kelas == null ? '' : ' • ${s.kelas}'}',
    );
  }

  Widget _bagianTugas(BuildContext context, OrtuTugasRekap t) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _judul(context, 'Tugas PKG', Icons.checklist_outlined),
            const SizedBox(height: 12),
            PkgProgressRing(value: t.persentase / 100, size: 44,
                child: const Icon(Icons.verified_outlined)),
            const SizedBox(height: 8),
            Text(
              '${t.terverifikasi} dari ${t.totalTugasAktif} tugas aktif '
              'terverifikasi (${t.persentase.toStringAsFixed(1)}%)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            PkgGrid(minWidth: 66, children: [
                _mini(context, 'Terverifikasi', t.terverifikasi,
                    Colors.green),
                _mini(context, 'Menunggu', t.menungguVerifikasi,
                    Colors.orange),
                _mini(context, 'Poin', t.poinTerverifikasi,
                    Theme.of(context).colorScheme.primary),
              ],
            ),
            const NavigationLink(
              path: '/tugas', label: 'Tugas anak', icon: Icons.checklist_outlined,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bagianQuran(BuildContext context, OrtuQuranRekap q) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _judul(context, 'Bacaan Al-Quran', Icons.menu_book_outlined),
            const SizedBox(height: 12),
            PkgGrid(minWidth: 66, children: [
                _mini(context, 'Terverifikasi', q.terverifikasiTotal,
                    Colors.green),
                _mini(context, 'Bulan ini', q.terverifikasiBulanIni,
                    Theme.of(context).colorScheme.primary),
                _mini(context, 'Menunggu', q.menungguVerifikasi,
                    Colors.orange),
                if (q.ditolak > 0)
                  _mini(context, 'Ditolak', q.ditolak, Colors.red),
              ],
            ),
            if (q.terakhirMembaca != null) ...[
              const SizedBox(height: 10),
              Text('Terakhir membaca: ${q.terakhirMembaca}',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            const NavigationLink(
              path: '/quran',
              label: 'Bacaan Quran anak',
              icon: Icons.menu_book_outlined,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bagianPresensi(BuildContext context, PresensiTotals p) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _judul(context, 'Kehadiran', Icons.fact_check_outlined),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: (p.persentaseKehadiran / 100).clamp(0.0, 1.0)),
            const SizedBox(height: 8),
            Text(
              '${p.persentaseKehadiran.toStringAsFixed(1)}% kehadiran '
              'dari ${p.total} catatan',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            // Terlambat tetap dihitung hadir (anak memang datang), tetapi
            // angkanya ditampilkan eksplisit supaya 100% tidak menyamarkan
            // keterlambatan.
            if (p.adaKeterlambatan) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.schedule_outlined,
                    size: 14,
                    color: Colors.orange.shade800,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Termasuk ${p.jumlahTerlambat} kali terlambat · '
                      'tepat waktu ${p.persentaseTepatWaktu.toStringAsFixed(1)}%',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Colors.orange.shade800),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _pil('Hadir ${p.hadir}', Colors.green),
                _pil('Terlambat ${p.terlambat}', Colors.orange),
                _pil('Izin ${p.izin}', Colors.blue),
                _pil('Sakit ${p.sakit}', Colors.purple),
                _pil('Alpha ${p.alpha}', Colors.red),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _daftarTugasTerbaru(BuildContext context, WidgetRef ref) {
    final async = ref.watch(ortuTugasProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _judul(context, 'Tugas terbaru anak', Icons.history),
            const SizedBox(height: 8),
            async.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text('$e'.replaceFirst('Exception: ', '')),
              data: (h) {
                final items = h.page.items.take(_previewCount);
                if (items.isEmpty) {
                  return const Text('Belum ada tugas yang dikerjakan.');
                }
                return Column(
                  children: items
                      .map((t) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              t.isVerified
                                  ? Icons.verified
                                  : Icons.hourglass_empty,
                              color:
                                  t.isVerified ? Colors.green : Colors.orange,
                              size: 20,
                            ),
                            title: Text(t.karakterNama),
                            subtitle: Text(
                              [
                                if (t.checkedAt != null)
                                  DateFormat('d MMM HH:mm', 'id')
                                      .format(t.checkedAt!),
                                if (t.isVerified && t.verifiedBy != null)
                                  'oleh ${t.verifiedBy}'
                                else if (!t.isVerified)
                                  'menunggu verifikasi pamong',
                                if (t.notes != null && t.notes!.isNotEmpty)
                                  '“${t.notes}”',
                              ].join(' • '),
                            ),
                            trailing: Text('${t.poin}'),
                          ))
                      .toList(growable: false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _riwayatPresensi(BuildContext context, WidgetRef ref) {
    final async = ref.watch(ortuPresensiProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _judul(context, 'Riwayat kehadiran', Icons.calendar_month_outlined),
            const SizedBox(height: 8),
            async.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text('$e'.replaceFirst('Exception: ', '')),
              data: (h) {
                if (h.page.items.isEmpty) {
                  return const Text('Belum ada catatan presensi.');
                }
                return Column(
                  children: [
                    if (h.bulanan.isNotEmpty) ...[
                      ...h.bulanan.take(3).map(
                            (b) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(child: Text(b.periode)),
                                  Text(
                                    'H${b.totals.hadir} T${b.totals.terlambat} '
                                    'I${b.totals.izin} S${b.totals.sakit} '
                                    'A${b.totals.alpha}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      const Divider(),
                    ],
                    ...h.page.items.take(_previewCount).map(
                          (p) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              p.isVerified
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              size: 20,
                              color: p.isVerified ? Colors.green : null,
                            ),
                            title: Text(
                              p.tanggal == null
                                  ? '-'
                                  : DateFormat('EEEE, d MMM yyyy', 'id')
                                      .format(p.tanggal!),
                            ),
                            subtitle: Text(
                              [
                                p.status,
                                if (p.jamMasuk != null)
                                  'masuk ${DateFormat('HH:mm').format(p.jamMasuk!)}',
                                if (p.jamKeluar != null)
                                  'keluar ${DateFormat('HH:mm').format(p.jamKeluar!)}',
                                if (p.keterangan != null &&
                                    p.keterangan!.isNotEmpty)
                                  p.keterangan!,
                              ].join(' • '),
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _judul(BuildContext context, String teks, IconData icon) => Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              teks,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );

  Widget _mini(BuildContext context, String label, int nilai, Color warna) =>
      Column(
          children: [
            PkgRollingNumber(
              nilai,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: warna, fontWeight: FontWeight.bold),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
      );

  Widget _pil(String teks, Color warna) => Chip(
        visualDensity: VisualDensity.compact,
        label: Text(teks),
        side: BorderSide(color: warna.withValues(alpha: 0.5)),
      );
}

class _ParentLinks extends StatelessWidget {
  const _ParentLinks();

  @override
  Widget build(BuildContext context) => const Card(
    child: Column(
      children: [
        NavigationLink(
          path: '/tugas/riwayat',
          label: 'Riwayat tugas',
          icon: Icons.history_outlined,
        ),
        NavigationLink(
          path: '/pencapaian',
          label: 'Pencapaian anak',
          icon: Icons.emoji_events_outlined,
        ),
        NavigationLink(
          path: '/belajar',
          label: 'Belajar',
          icon: Icons.auto_stories_outlined,
          subtitle: 'Doa, materi, dan karakter',
        ),

      ],
    ),
  );
}
