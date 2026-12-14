import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/navigation/navigation_hubs.dart';
import '../../../app/navigation/notification_focus.dart';
import '../../../shared/widgets/pkg_ui.dart';
import 'task_focus.dart';
import 'tugas_riwayat_screen.dart';
import '../../../app/providers.dart';
import '../../../core/storage/session_store.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../auth/application/auth_controller.dart';
import '../../notifications/notification_center.dart';
import '../../pencapaian_pkg/pencapaian_pkg.dart';
import '../../pencapaian_pkg/perjalanan_pkg_card.dart';
import '../data/tugas_pkg.dart';

/// Tanggal yang sedang dilihat (default hari ini).
class TugasTanggalController extends Notifier<DateTime> {
  @override
  DateTime build() => DateTime.now();

  void set(DateTime d) => state = d;
}

final tugasTanggalProvider = NotifierProvider<TugasTanggalController, DateTime>(
  TugasTanggalController.new,
);

final tugasHarianProvider = FutureProvider<TugasHarian>((ref) async {
  ref.watch(authControllerProvider.select((auth) => auth.session));
  final tanggal = ref.watch(tugasTanggalProvider);
  final result = await ref
      .watch(tugasRepositoryProvider)
      .harian(date: DateFormat('yyyy-MM-dd').format(tanggal));
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat tugas');
  }
  return result.data!;
});

class TugasScreen extends ConsumerStatefulWidget {
  const TugasScreen({super.key});

  @override
  ConsumerState<TugasScreen> createState() => _TugasScreenState();
}

class _TugasScreenState extends ConsumerState<TugasScreen> {
  int? _mengirim;

  /// Cegah pemeriksaan ganda untuk data yang sama dalam satu build cycle.
  String? _terakhirDiperiksa;

  /// Bandingkan checklist terverifikasi dengan yang sudah pernah diberitahukan,
  /// lalu munculkan notifikasi lokal untuk yang baru.
  ///
  /// Dipanggil dari `build` (bukan `initState`) karena datanya asinkron; kunci
  /// [_terakhirDiperiksa] memastikan satu payload hanya diperiksa sekali.
  void _cekVerifikasiBaru(TugasHarian data) {
    final isOrtu =
        ref.read(authControllerProvider).session?.actor == AuthActor.ortu;
    // Notifikasi ditujukan ke siswa pemilik tugas, bukan ke akun pemantau.
    // Only use legacy polling when the server explicitly lacks the inbox.
    if (isOrtu || data.meta.readOnly || !ProviderScope.containerOf(context, listen: false).exists(notificationCenterProvider) ||
        !ref.watch(notificationCenterProvider.select((center) => center.unavailable))) {
      return;
    }

    final terverifikasi = <({int id, String nama})>[];
    for (final t in data.items) {
      final c = t.checklist;
      if (c != null && c.isVerified && c.id > 0) {
        terverifikasi.add((id: c.id, nama: t.nama));
      }
    }
    // Daftar kosong tetap dikirim: VerifikasiWatcher memakainya untuk menetapkan
    // garis dasar, supaya verifikasi pertama yang datang nanti tidak dianggap
    // riwayat lama dan ikut ditelan.
    final kunci =
        '${data.meta.date}|'
        '${terverifikasi.map((e) => e.id).join(',')}';
    if (_terakhirDiperiksa == kunci) return;
    _terakhirDiperiksa = kunci;

    // Tidak ditunggu: notifikasi bersifat pelengkap, kegagalannya sudah
    // ditelan di lapisan NotifikasiLokal.
    ref.read(verifikasiWatcherProvider).periksa(terverifikasi);
  }

  Future<void> _kerjakan(TugasPkg t, TugasHarianMeta meta, [VoidCallback? done]) async {
    final session = ref.read(authControllerProvider).session;
    if (session == null || session.actor != AuthActor.siswa || session.isExpired ||
        meta.readOnly || _mengirim != null || t.id <= 0 || t.sudahDikerjakan ||
        t.blockedByWebProof || (meta.maxDate != null && meta.date != meta.maxDate)) {
      return;
    }

    int? clicks;
    if (t.isKlik) {
      final target = t.targetKlik ?? 1;
      var count = 0;
      clicks = await showDialog<int>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: Text(t.nama),
            content: Text('$count / $target klik'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  if (count >= target) return;
                  update(() => count++);
                  if (count == target) Navigator.pop(context, count);
                },
                child: const Text('Klik'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || clicks == null) return;
    }
    String? hasilTeks;
    if (t.isTeks) {
      hasilTeks = await _tanyaTeks(t);
      if (hasilTeks == null) return;
    }

    if (!mounted || session.isExpired || !identical(ref.read(authControllerProvider).session, session)) return;
    setState(() => _mengirim = t.id);
    final result = await ref
        .read(tugasRepositoryProvider)
        .submit(
          t.id,
          hasilTeks: hasilTeks,
          clickCount: clicks,
        );
    if (!mounted) return;
    setState(() => _mengirim = null);
    if (!identical(ref.read(authControllerProvider).session, session)) return;

    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? 'Gagal mengirim tugas')),
      );
      return;
    }

    ref.invalidate(tugasHarianProvider);
    ref.invalidate(tugasRiwayatProvider);
    ref.invalidate(tugasRingkasanProvider);

    ref.invalidate(pencapaianPkgProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${t.nama}" tercatat. Menunggu verifikasi pamong.')),
    );
    done?.call();
  }

  /// Komentar orang tua pada satu pengerjaan.
  ///
  /// Backend hanya menerima ini dari token ortu (`POST
  /// /tugas-pkg/checklist/{id}/comment`), jadi tombolnya pun hanya muncul di
  /// mode ortu dan hanya untuk tugas yang sudah dikerjakan (checklist ada).
  Future<void> _komentari(TugasPkg t, [VoidCallback? done]) async {
    final session = ref.read(authControllerProvider).session;
    if (session == null || session.actor != AuthActor.ortu || _mengirim != null) return;
    final checklistId = t.checklist?.id;
    if (checklistId == null || checklistId <= 0) return;

    final teks = await tanyaTeksDialog(
      context,
      judul: 'Komentar untuk "${t.nama}"',
      pesan: 'Komentar akan terlihat oleh anak dan pamong.',
      labelField: 'Tulis komentar',
      tombol: 'Kirim',
      maxLines: 4,
      maxLength: 500,
      autofocus: true,
    );
    if (teks == null || teks.trim().isEmpty) return;

    if (!mounted || session.isExpired || !identical(ref.read(authControllerProvider).session, session)) return;
    setState(() => _mengirim = t.id);
    final result = await ref
        .read(tugasRepositoryProvider)
        .comment(checklistId, teks);
    if (!mounted) return;
    setState(() => _mengirim = null);
    if (!identical(ref.read(authControllerProvider).session, session)) return;

    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? 'Gagal mengirim komentar')),
      );
      return;
    }
    ref.invalidate(tugasHarianProvider);
    ref.invalidate(tugasRiwayatProvider);
    ref.invalidate(tugasRingkasanProvider);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Komentar terkirim')));
    done?.call();
  }

  Future<String?> _tanyaTeks(TugasPkg t) async {
    // Dialog + controller-nya dibungkus TextInputDialog agar controller tidak
    // di-dispose saat TextField masih hidup (crash `_dependents.isEmpty`).
    final hasil = await tanyaTeksDialog(
      context,
      judul: t.nama,
      pesan: t.targetTeks,
      labelField: 'Tulis hasilnya',
      tombol: 'Kirim',
      maxLines: 4,
      autofocus: true,
    );
    if (hasil == null || hasil.isEmpty) return null;
    return hasil;
  }

  Future<void> _pilihTanggal(TugasHarianMeta meta) async {
    final now = DateTime.now();
    final min =
        DateTime.tryParse(meta.minDate ?? '') ??
        now.subtract(const Duration(days: 30));
    final max = DateTime.tryParse(meta.maxDate ?? '') ?? now;
    final last = max.isBefore(min) ? min : max;
    final selected = DateTime.tryParse(meta.date) ?? last;
    final dipilih = await showDatePicker(
      context: context,
      initialDate: selected.isBefore(min) ? min : selected.isAfter(last) ? last : selected,
      firstDate: min,
      lastDate: last,
    );
    if (mounted && dipilih != null) {
      ref.read(tugasTanggalProvider.notifier).set(dipilih);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = NotificationFocus.maybeOf(context);
    final auth = ref.watch(authControllerProvider);
    final theme = Theme.of(context);
    final session = auth.session;
    final isOrtu = session?.actor == AuthActor.ortu;
    final perjalananSession = auth.isAuthenticated &&
            session != null &&
            session.actor.isGenerus
        ? session
        : null;

    if (perjalananSession == null || perjalananSession.isExpired) return const SizedBox.shrink();
    if (target?.type == 'task') {
      return PopScope(
        canPop: isOrtu,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !isOrtu) context.go('/tugas');
        },
        child: TaskFocus(
        title: 'Detail tugas', path: '/tugas', busy: _mengirim != null,
        builder: (value, close) {
          final (:task, :meta) = value as ({TugasPkg task, TugasHarianMeta meta});
          return _TugasCard(
            tugas: task,
            readOnly: isOrtu || meta.readOnly,
            isOrtu: isOrtu,
            mengirim: _mengirim != null,
            onKerjakan: () => _kerjakan(task, meta, close),
            onKomentar: () => _komentari(task, close),
          );
        },
      ));
    }
    final harian = ref.watch(tugasHarianProvider);
    return RefreshIndicator(
      onRefresh: () async {
        try {
          await Future.wait([
            ref.refresh(tugasHarianProvider.future),
            ref.refresh(pencapaianPkgProvider(perjalananSession).future),
          ]);
        } catch (_) {
          // Masing-masing provider menampilkan error dan tombol coba lagi.
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: pkgPagePadding(MediaQuery.sizeOf(context).width),
        children: [
          if (harian.asData?.value.meta case final summary? when !harian.isLoading)
            PkgHero(
              title: '${summary.selesai} dari ${summary.total} tugas diajukan',
              subtitle: '${summary.sisa} tersisa · ${summary.poinTerkumpul} poin potensi',
            ),
          const SizedBox(height: 12),
          PkgGrid(maxColumns: 2, minWidth: 340, children: [
            PerjalananPkgCard(key: ObjectKey(perjalananSession), session: perjalananSession),
            Column(children: [
              const Card(child: Column(children: [
                NavigationLink(path: '/tugas/riwayat', label: 'Riwayat tugas', icon: Icons.history_outlined),
                NavigationLink(path: '/pencapaian', label: 'Pencapaian', icon: Icons.emoji_events_outlined),
              ])),
              if (!isOrtu)
                Card(
                  color: theme.colorScheme.primaryContainer,
                  child: ListTile(
                    textColor: theme.colorScheme.onPrimaryContainer,
                    iconColor: theme.colorScheme.onPrimaryContainer,
                    leading: const Icon(Icons.face_retouching_natural_outlined),
                    title: const Text('Presensi wajah'),
                    subtitle: const Text('Scan cepat dengan GPS sesuai radius lokasi admin.'),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 18),
                    onTap: () => context.push('/presensi-wajah'),
                  ),
                ),
            ]),
          ]),
          ...harian.when<List<Widget>>(
            skipLoadingOnRefresh: false,
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, _) => [
              ErrorPanel(
                message: '$e'.replaceFirst('Exception: ', ''),
                onRetry: () => ref.invalidate(tugasHarianProvider),
              ),
            ],
            data: (data) {
              final meta = data.meta;
              _cekVerifikasiBaru(data);
              return [

              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _labelTanggal(meta.date),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Pilih tanggal',
                              onPressed: () => _pilihTanggal(meta),
                              icon: const Icon(Icons.calendar_month_outlined),
                            ),
                          ],
                        ),
                        Text('${data.items.where((t) => t.checklist?.isVerified == true).length} terverifikasi · ${meta.selesai} diajukan'),
                        const SizedBox(height: 12),
                        LinearProgressIndicator(
                          value: meta.progress.clamp(0.0, 1.0), minHeight: 8,
                          semanticsLabel: 'Progres pengajuan tugas',
                        ),
                        if (meta.maxDate != null && meta.maxDate != meta.date)
                          const Text('Riwayat harian · tugas hanya dapat dikerjakan hari ini.'),
                        if (isOrtu || meta.readOnly) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.visibility_outlined, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    isOrtu ? 'Mode orang tua: hanya memantau. Tugas dikerjakan oleh siswa.'
                                        : 'Mode baca saja.',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (data.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: ErrorPanel(
                    message: 'Tidak ada tugas untuk tanggal ini.',
                  ),
                ),
              if (data.items.isNotEmpty) ...[
                const PkgSectionTitle('Daftar tugas', icon: Icons.checklist),
                const SizedBox(height: 12),
                PkgGrid(maxColumns: 2, minWidth: 340, children: [
                  for (final task in data.items)
                    _TugasCard(
                      tugas: task,
                      readOnly: isOrtu || meta.readOnly || (meta.maxDate != null && meta.maxDate != meta.date),
                      isOrtu: isOrtu,
                      mengirim: _mengirim == task.id,
                      onKerjakan: () => _kerjakan(task, meta),
                      onKomentar: () => _komentari(task),
                    ),
                ]),
              ],
              ];
            },
          ),
        ],
      ),
    );
  }

  String _labelTanggal(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    final hariIni = DateTime.now();
    final sama =
        d.year == hariIni.year &&
        d.month == hariIni.month &&
        d.day == hariIni.day;
    final teks = DateFormat('EEEE, d MMMM yyyy', 'id').format(d);
    return sama ? 'Hari ini · $teks' : teks;
  }
}

class _TugasCard extends StatelessWidget {
  const _TugasCard({
    required this.tugas,
    required this.readOnly,
    required this.isOrtu,
    required this.mengirim,
    required this.onKerjakan,
    required this.onKomentar,
  });

  final TugasPkg tugas;
  final bool readOnly;
  final bool isOrtu;
  final bool mengirim;
  final VoidCallback onKerjakan;
  final VoidCallback onKomentar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selesai = tugas.sudahDikerjakan;
    final terverifikasi = tugas.checklist?.isVerified ?? false;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selesai
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                  ),
                  child: Icon(
                    selesai ? Icons.check : _ikonJenis(tugas.jenisPenyelesaian),
                    size: 18,
                    color: selesai
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tugas.nama,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${tugas.kategoriLabel ?? tugas.kategori ?? 'Umum'}'
                        ' · ${tugas.poin} poin',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (terverifikasi)
                  Tooltip(
                    message: 'Sudah diverifikasi pamong',
                    child: Icon(
                      Icons.verified,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!selesai) Text('Belum diajukan', style: theme.textTheme.labelLarge),
            if (tugas.checklist?.notes case final notes? when terverifikasi)
              Text('Catatan pamong: $notes'),
            if (tugas.tanggalSelesai case final date?)
              Text('Batas akhir: ${DateFormat('d MMM yyyy', 'id').format(date)}'),
            if (tugas.targetTeks case final target?) Text('Target: $target'),
            if (tugas.karakterLabel case final String label)
              Text('Karakter Luhur: $label', style: theme.textTheme.bodySmall),
            if (tugas.deskripsi != null) ...[
              const SizedBox(height: 8),
              Text(tugas.deskripsi!, style: theme.textTheme.bodySmall),
            ],
            if (tugas.checklist?.hasilTeks != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  tugas.checklist!.hasilTeks!,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            if ((tugas.checklist?.komentarOrtu ?? const []).isNotEmpty) ...[
              const SizedBox(height: 10),
              ...tugas.checklist!.komentarOrtu.map(
                (k) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.chat_bubble_outline, size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          k.comment,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (tugas.blockedByWebProof) ...[
              const SizedBox(height: 10),
              Text(
                'Tugas ini wajib melampirkan bukti foto/suara — kerjakan lewat '
                'web karena unggah bukti belum tersedia di aplikasi.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            if (!readOnly && !selesai && !tugas.blockedByWebProof && tugas.id > 0) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: mengirim ? null : onKerjakan,
                  icon: mengirim
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(_ikonJenis(tugas.jenisPenyelesaian), size: 18),
                  label: Text(_labelAksi(tugas)),
                ),
              ),
            ],
            if (selesai) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(
                    terverifikasi
                        ? 'Selesai & terverifikasi'
                        : 'Selesai, menunggu verifikasi pamong',
                    style: theme.textTheme.bodySmall,
                  )),
                ],
              ),
            ],
            // Komentar hanya boleh dikirim akun ortu, dan hanya jika sudah ada
            // baris checklist di server (id > 0) — tanpa itu endpoint 404.
            if (isOrtu && (tugas.checklist?.id ?? 0) > 0) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: mengirim ? null : onKomentar,
                  icon: mengirim
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('Beri komentar'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static IconData _ikonJenis(String jenis) => switch (jenis) {
    'teks' => Icons.edit_note_outlined,
    'klik' => Icons.touch_app_outlined,
    _ => Icons.check_box_outlined,
  };

  static String _labelAksi(TugasPkg t) => switch (t.jenisPenyelesaian) {
    'teks' => 'Tulis & kirim',
    'klik' => 'Mulai ${t.targetKlik ?? 1} klik',
    _ => 'Tandai selesai',
  };
}
