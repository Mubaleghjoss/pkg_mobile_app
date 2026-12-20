import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../shared/motion/motion.dart';
import '../../../app/navigation/notification_focus.dart';
import '../../../core/storage/session_store.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../auth/application/auth_controller.dart';
import '../../tugas/presentation/task_focus.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../data/verifikasi_models.dart';
import '../data/verifikasi_repository.dart';

/// Filter status antrean yang sedang dipilih.
class VerifikasiFilterController extends Notifier<String> {
  @override
  String build() => 'unverified';

  void set(String v) => state = v;
}

final verifikasiFilterProvider =
    NotifierProvider<VerifikasiFilterController, String>(
  VerifikasiFilterController.new,
);

class _Page extends Notifier<int> {
  @override
  int build() {
    ref.watch(verifikasiFilterProvider);
    ref.watch(authControllerProvider.select((auth) => auth.session));
    return 1;
  }

  void show(int page) => state = page;
}

final _page = NotifierProvider<_Page, int>(_Page.new);

final verifikasiListProvider = FutureProvider<AntreanVerifikasi>((ref) async {
  final status = ref.watch(verifikasiFilterProvider);
  final page = ref.watch(_page);
  ref.watch(authControllerProvider.select((auth) => auth.session));
  final result = await ref
      .watch(verifikasiRepositoryProvider)
      .list(status: status, perPage: 30, page: page);
  if (!result.ok || result.data == null) {
    throw Exception(result.error ?? 'Gagal memuat antrean verifikasi');
  }
  return result.data!;
});

/// Antrean verifikasi tugas PKG untuk pamong/admin.
///
/// Pamong hanya melihat siswa binaannya (backend memaksa lingkup tersebut);
/// admin melihat seluruh siswa. Bukti foto/voice tidak ditampilkan di sini —
/// unggahan bukti tetap lewat web — app hanya menandai keberadaannya.
class VerifikasiScreen extends ConsumerStatefulWidget {
  const VerifikasiScreen({super.key});

  @override
  ConsumerState<VerifikasiScreen> createState() => _VerifikasiScreenState();
}

class _VerifikasiScreenState extends ConsumerState<VerifikasiScreen> {
  final _dipilih = <int>{};
  bool _sibuk = false;

  bool _current(AuthSession? session) => mounted && session != null &&
      !session.isExpired && identical(ref.read(authControllerProvider).session, session);

  Future<void> _verifikasi(VerifikasiItem item, [VoidCallback? done]) async {
    final session = ref.read(authControllerProvider).session;
    final notes = await _tanyaCatatan(
      judul: 'Verifikasi tugas',
      pesan: '${item.karakterNama} — ${item.siswaNama}',
      label: 'Catatan pamong (opsional)',
      tombol: 'Verifikasi',
    );
    if (notes == null || _sibuk || !_current(session)) return;

    setState(() => _sibuk = true);
    final r = await ref
        .read(verifikasiRepositoryProvider)
        .verify(item.id, notes: notes.isEmpty ? null : notes);
    if (!mounted) return;
    setState(() => _sibuk = false);
    if (!_current(session)) return;

    final updated = r.data?.item;
    if (!r.ok || updated == null || updated.id != item.id || !updated.isVerified) {
      _pesan(r.error ?? 'Gagal memverifikasi');
      return;
    }
    _dipilih.remove(item.id);
    ref.invalidate(verifikasiListProvider);
    _pesan('Terverifikasi. +${r.data!.poin} poin untuk ${item.siswaNama}', success: true);
    done?.call();
  }

  Future<void> _batalkan(VerifikasiItem item) async {
    final session = ref.read(authControllerProvider).session;
    final reason = await _tanyaCatatan(
      judul: 'Batalkan verifikasi?',
      pesan: 'Poin yang sudah diberikan akan ditarik kembali.',
      label: 'Alasan (minimal 5 karakter)',
      tombol: 'Tarik verifikasi',
    );
    if (reason == null || !_current(session)) return;
    if (reason.trim().runes.length < 5) {
      _pesan('Alasan wajib diisi minimal 5 karakter.');
      return;
    }

    setState(() => _sibuk = true);
    final r = await ref
        .read(verifikasiRepositoryProvider)
        .unverify(item.id, reason: reason.trim());
    if (!mounted) return;
    setState(() => _sibuk = false);
    if (!_current(session)) return;

    if (!r.ok) {
      _pesan(r.error ?? 'Gagal membatalkan verifikasi');
      return;
    }
    ref.invalidate(verifikasiListProvider);
    _pesan('Verifikasi dibatalkan. −${r.data?.poin ?? 0} poin');
  }

  Future<void> _verifikasiMassal() async {
    if (_dipilih.isEmpty) return;
    final session = ref.read(authControllerProvider).session;
    final ids = _dipilih.toList(growable: false);
    final notes = await _tanyaCatatan(
      judul: 'Verifikasi ${ids.length} tugas',
      pesan: 'Tugas yang gagal akan dilaporkan satu per satu.',
      label: 'Catatan untuk semua (opsional)',
      tombol: 'Verifikasi semua',
    );
    if (notes == null || _sibuk || !_current(session)) return;

    setState(() => _sibuk = true);
    final r = await ref
        .read(verifikasiRepositoryProvider)
        .bulkVerify(ids, notes: notes.isEmpty ? null : notes);
    if (!mounted) return;
    setState(() => _sibuk = false);
    if (!_current(session)) return;

    if (!r.ok || r.data == null) {
      _pesan(r.error ?? 'Gagal verifikasi massal');
      return;
    }
    final hasil = r.data!;
    setState(() => _dipilih.removeAll(hasil.berhasil));
    ref.invalidate(verifikasiListProvider);

    if (hasil.gagal.isEmpty) {
      if (ids.isEmpty || hasil.berhasil.length != ids.length ||
          !hasil.berhasil.toSet().containsAll(ids)) {
        _pesan('Verifikasi belum dapat dikonfirmasi. Periksa antrean.');
        return;
      }
      _pesan('${hasil.berhasil.length} tugas diverifikasi '
          '(+${hasil.totalPoin} poin)', success: true);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('${hasil.berhasil.length} berhasil, '
            '${hasil.gagal.length} gagal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: hasil.gagal
              .map((g) => Text('• #${g.id}: ${g.alasan}'))
              .toList(growable: false),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
        ],
      ),
    );
  }

  /// Mengembalikan null bila dibatalkan, string (boleh kosong) bila lanjut.
  Future<String?> _tanyaCatatan({
    required String judul,
    required String pesan,
    required String label,
    required String tombol,
  }) async {
    // Controller dimiliki oleh _CatatanDialog (StatefulWidget), BUKAN dibuat
    // di sini lalu di-dispose setelah showDialog selesai: cara itu membuang
    // controller saat TextField masih hidup selama animasi keluar dialog dan
    // memicu crash `Failed assertion: '_dependents.isEmpty': is not true`
    // (terbukti di emulator saat menekan Verifikasi pada dialog).
    return tanyaTeksDialog(
      context,
      judul: judul,
      pesan: pesan,
      labelField: label,
      tombol: tombol,
      maxLength: 500,
    );
  }

  void _pesan(String teks, {bool success = false}) {
    if (!mounted) return;
    if (success) PkgMotion.haptic(context, success: true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Row(children: [
      if (success) ...[
        Icon(Icons.verified, color: Theme.of(context).colorScheme.onInverseSurface),
        const SizedBox(width: 8),
      ],
      Expanded(child: Text(teks)),
    ])));
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || auth.session?.isExpired != false || auth.session?.actor != AuthActor.staff) {
      return const SizedBox.shrink();
    }
    ref.listen(authControllerProvider.select((auth) => auth.session), (_, _) => _dipilih.clear());
    if (NotificationFocus.maybeOf(context)?.type == 'submission') {
      return TaskFocus(
        title: 'Tinjau pengajuan', path: '/verifikasi', busy: _sibuk,
        builder: (value, close) => _kartu(value as VerifikasiItem, close),
      );
    }
    final status = ref.watch(verifikasiFilterProvider);
    final async = ref.watch(verifikasiListProvider);

    return Stack(
      children: [
        PkgRefresh(
          onRefresh: () async {
            setState(_dipilih.clear);
            try {
              final pending = ref.refresh(verifikasiListProvider.future);
              await pending;
            } catch (_) {
              // Retry is exposed by the error panel.
            }
          },
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(
              children: [
                const SizedBox(height: 80),
                ErrorPanel(
                  message: '$e'.replaceFirst('Exception: ', ''),
                  onRetry: () => ref.invalidate(verifikasiListProvider),
                ),
              ],
            ),
            data: (antrean) {
              final items = antrean.page.items;
              return ListView(
                key: ValueKey((status, antrean.page.meta.currentPage)),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: pkgPagePadding(MediaQuery.sizeOf(context).width, bottom: 112),
                children: [
                  _ringkasan(antrean.ringkasan),
                  const SizedBox(height: 12),
                  _filterChips(status),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(switch (status) {
                          'verified' => 'Belum ada tugas terverifikasi.',
                          'unverified' => 'Tidak ada tugas menunggu verifikasi.',
                          _ => 'Belum ada pengajuan tugas.',
                        }),
                      ),
                    )
                  else
                    PkgGrid(maxColumns: 2, minWidth: 340, children: [
                      for (final (index, item) in items.indexed)
                        PkgStagger(key: ValueKey(item.id), index: index,
                          id: ('verification', item.id), child: _kartu(item)),
                    ]),
                  if (antrean.page.meta.lastPage > 1 || antrean.page.meta.currentPage > 1)
                    _pager(antrean),
                ],
              );
            },
          ),
        ),
        if (_dipilih.isNotEmpty)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              heroTag: 'fab-verifikasi-massal',
              onPressed: _sibuk ? null : _verifikasiMassal,
              icon: const Icon(Icons.done_all),
              label: PkgSwap(child: Text('Verifikasi ${_dipilih.length}', key: ValueKey(_dipilih.length))),
            ),
          ),
        if (_sibuk)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x33000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }

  Widget _ringkasan(VerifikasiMeta meta) => PkgHero(
    title: '${meta.menunggu} menunggu verifikasi',
    subtitle: '${meta.terverifikasi} terverifikasi · ${meta.seluruhSiswa ? 'Semua siswa' : 'Siswa binaan'}',
  );

  Widget _pager(AntreanVerifikasi data) {
    final meta = data.page.meta;
    void show(int page) {
      setState(_dipilih.clear);
      ref.read(_page.notifier).show(page);
    }
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(tooltip: 'Sebelumnya', icon: const Icon(Icons.chevron_left),
          onPressed: meta.currentPage > 1 ? () => show(meta.currentPage - 1) : null),
        Text('Hal. ${meta.currentPage} dari ${meta.lastPage}'),
        IconButton(tooltip: 'Berikutnya', icon: const Icon(Icons.chevron_right),
          onPressed: meta.hasMore ? () => show(meta.currentPage + 1) : null),
      ],
    );
  }

  Widget _filterChips(String status) {
    const opsi = [
      ('unverified', 'Menunggu'),
      ('verified', 'Terverifikasi'),
      ('all', 'Semua'),
    ];
    return Wrap(
      spacing: 8,
      children: opsi
          .map(
            (o) => PkgPress(child: ChoiceChip(
              label: Text(o.$2),
              selected: status == o.$1,
              onSelected: (_) {
                setState(_dipilih.clear);
                ref.read(verifikasiFilterProvider.notifier).set(o.$1);
              },
            )),
          )
          .toList(growable: false),
    );
  }

  Widget _kartu(VerifikasiItem item, [VoidCallback? done]) {
    final tgl = item.checkedAt == null
        ? '-'
        : DateFormat('d MMM yyyy HH:mm', 'id').format(item.checkedAt!);
    final terpilih = _dipilih.contains(item.id);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!item.isVerified && done == null && item.id > 0)
                  Checkbox(
                    semanticLabel: 'Pilih pengajuan ${item.siswaNama} untuk ${item.karakterNama}',
                    value: terpilih,
                    onChanged: (v) => setState(() {
                      if (v ?? false) {
                        _dipilih.add(item.id);
                      } else {
                        _dipilih.remove(item.id);
                      }
                    }),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.karakterNama,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${item.siswaNama} • ${item.siswaNis}'
                        '${item.kelas == null ? '' : ' • ${item.kelas}'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(),
            Text('${item.isVerified ? 'Terverifikasi' : 'Menunggu verifikasi'} · ${item.poin} poin · #${item.id}',
              style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Text('Dikerjakan: $tgl',
                style: Theme.of(context).textTheme.bodySmall),
            if (item.hasilTeks != null && item.hasilTeks!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Jawaban: ${item.hasilTeks}'),
            ],
            if (item.studentNote != null && item.studentNote!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Catatan siswa: ${item.studentNote}',
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            if (item.adaBukti || item.proofRequirement == 'required_any')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  children: [
                    if (item.hasProofPhoto)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.photo_outlined, size: 16),
                        label: Text('Foto'),
                      ),
                    if (item.hasProofVoice)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.mic_none, size: 16),
                        label: Text('Voice'),
                      ),
                    if (item.proofRequirement == 'required_any' &&
                        !item.adaBukti)
                      const Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.warning_amber, size: 16),
                        label: Text('Bukti wajib — cek di web'),
                      ),
                  ],
                ),
              ),
            if (item.isVerified) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.verified, size: 16, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Diverifikasi ${item.verifiedBy ?? '-'}'
                      '${item.notes == null || item.notes!.isEmpty ? '' : ' — ${item.notes}'}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: item.isVerified
                  ? TextButton.icon(
                      onPressed: _sibuk || item.id <= 0 ? null : () => _batalkan(item),
                      icon: const Icon(Icons.undo, size: 18),
                      label: const Text('Batalkan'),
                    )
                  : FilledButton.icon(
                      onPressed: _sibuk || item.id <= 0 ? null : () => _verifikasi(item, done),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Verifikasi'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
