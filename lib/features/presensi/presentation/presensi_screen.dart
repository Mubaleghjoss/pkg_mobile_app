import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/schedule_focus.dart';
import '../../../core/network/paginated.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../../auth/application/auth_controller.dart';
import '../application/presensi_access.dart';
import '../data/presensi_repository.dart';

/// State daftar presensi: paginasi + filter tanggal/status/verifikasi.
class PresensiListState {
  const PresensiListState({
    this.items = const [],
    this.meta =
        const PageMeta(currentPage: 0, lastPage: 1, perPage: 15, total: 0),
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.tanggal,
    this.status,
    this.verified,
  });

  final List<Presensi> items;
  final PageMeta meta;
  final bool loading;
  final bool loadingMore;
  final String? error;

  /// Filter `tanggal` (Y-m-d) — null berarti semua tanggal.
  final String? tanggal;
  final String? status;
  final bool? verified;

  bool get hasMore => meta.currentPage < meta.lastPage;
  bool get hasFilter => tanggal != null || status != null || verified != null;

  PresensiListState copyWith({
    List<Presensi>? items,
    PageMeta? meta,
    bool? loading,
    bool? loadingMore,
    String? error,
    bool clearError = false,
    String? tanggal,
    String? status,
    bool? verified,
    bool clearFilters = false,
  }) =>
      PresensiListState(
        items: items ?? this.items,
        meta: meta ?? this.meta,
        loading: loading ?? this.loading,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : (error ?? this.error),
        tanggal: clearFilters ? tanggal : (tanggal ?? this.tanggal),
        status: clearFilters ? status : (status ?? this.status),
        verified: clearFilters ? verified : (verified ?? this.verified),
      );
}

class PresensiListController extends Notifier<PresensiListState> {
  int _requestGeneration = 0;

  @override
  PresensiListState build() {
    Future.microtask(refresh);
    return const PresensiListState(loading: true);
  }

  Future<void> refresh() async {
    final generation = ++_requestGeneration;
    state = state.copyWith(
      loading: true,
      loadingMore: false,
      clearError: true,
    );
    final result = await ref.read(presensiRepositoryProvider).list(
          page: 1,
          tanggal: state.tanggal,
          status: state.status,
          verified: state.verified,
        );
    if (!ref.mounted || generation != _requestGeneration) return;
    if (!result.ok || result.data == null) {
      state = state.copyWith(loading: false, items: const [], error: result.error ?? 'Daftar presensi tidak tersedia.');
      return;
    }
    state = state.copyWith(
      loading: false,
      items: result.data!.items,
      meta: result.data!.meta,
      clearError: true,
    );
  }

  Future<void> applyFilter({
    String? tanggal,
    String? status,
    bool? verified,
  }) async {
    state = state.copyWith(
      clearFilters: true,
      tanggal: tanggal,
      status: status,
      verified: verified,
    );
    await refresh();
  }

  Future<void> clearFilter() async {
    state = state.copyWith(clearFilters: true);
    await refresh();
  }

  Future<void> loadMore() async {
    if (state.loadingMore || state.loading || !state.hasMore) return;
    final generation = _requestGeneration;
    state = state.copyWith(loadingMore: true);
    final result = await ref.read(presensiRepositoryProvider).list(
          page: state.meta.currentPage + 1,
          tanggal: state.tanggal,
          status: state.status,
          verified: state.verified,
        );
    if (!ref.mounted || generation != _requestGeneration) return;
    if (!result.ok || result.data == null) {
      state = state.copyWith(loadingMore: false, error: result.error);
      return;
    }
    state = state.copyWith(
      loadingMore: false,
      items: [...state.items, ...result.data!.items],
      meta: result.data!.meta,
      clearError: true,
    );
  }

  /// Verifikasi satu baris; state diperbarui di tempat (tanpa reload penuh).
  Future<String?> verify(int id) async {
    final result = await ref.read(presensiRepositoryProvider).verify(id);
    if (!result.ok || result.data == null) {
      return result.error ?? 'Gagal memverifikasi presensi';
    }
    _replace(result.data!);
    return null;
  }

  void _replace(Presensi updated) {
    state = state.copyWith(
      items: state.items
          .map((p) => p.id == updated.id ? updated : p)
          .toList(growable: false),
    );
  }

  /// Dipakai layar form setelah update supaya baris langsung sinkron.
  void applyUpdated(Presensi updated) => _replace(updated);
}

final presensiListControllerProvider =
    NotifierProvider<PresensiListController, PresensiListState>(
        PresensiListController.new);

class PresensiScreen extends ConsumerStatefulWidget {
  const PresensiScreen({super.key});

  @override
  ConsumerState<PresensiScreen> createState() => _PresensiScreenState();
}

class _PresensiScreenState extends ConsumerState<PresensiScreen> {
  final _scrollCtrl = ScrollController();
  bool _openingManual = false;
  final _verifying = <int>{};

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      if (_scrollCtrl.position.pixels >=
          _scrollCtrl.position.maxScrollExtent - 300) {
        ref.read(presensiListControllerProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isPresensiStaff) {
      return const NoPermissionPanel(permission: 'view_attendance');
    }

    // The shell owns the extended Scan QR FAB (56 + 16 margin).
    return ScheduleFocus(child: Padding(
      padding: const EdgeInsets.only(bottom: 84),
      child: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (auth.canCreateManualAttendance)
                  FilledButton.icon(
                    onPressed: _openingManual ? null : _openManual,
                    icon: const Icon(Icons.edit_calendar_outlined),
                    label: const Text('Catat Presensi'),
                  ),
                if (auth.canReadAttendance)
                  OutlinedButton.icon(
                    onPressed: () => context.push('/presensi/statistik'),
                    icon: const Icon(Icons.insights_outlined),
                    label: const Text('Statistik'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => context.push('/presensi-wajah'),
                  icon: const Icon(Icons.face_retouching_natural_outlined),
                  label: const Text('Presensi Wajah'),
                ),
              ],
            ),
          ),
        ),
        if (auth.canReadAttendance)
          Expanded(child: _buildList(canManage: auth.canEditAttendance))
        else
          const Expanded(
            child: NoPermissionPanel(permission: 'view_attendance'),
          ),
      ],
    )));
  }

  Future<void> _openManual() async {
    if (_openingManual ||
        !ref.read(authControllerProvider).canCreateManualAttendance) {
      return;
    }
    setState(() => _openingManual = true);
    try {
      final saved = await context.push<bool>('/presensi/baru');
      if (!mounted || saved != true) return;
      if (ref.read(authControllerProvider).canReadAttendance) {
        await ref.read(presensiListControllerProvider.notifier).refresh();
      }
    } finally {
      if (mounted) setState(() => _openingManual = false);
    }
  }

  Widget _buildList({required bool canManage}) {
    final state = ref.watch(presensiListControllerProvider);
    final notifier = ref.read(presensiListControllerProvider.notifier);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _openFilter(state, notifier),
              icon: Badge(
                isLabelVisible: state.hasFilter,
                child: const Icon(Icons.filter_list),
              ),
              label: PkgSwap(child: Text(state.hasFilter ? 'Filter aktif' : 'Filter presensi', key: ValueKey(state.hasFilter))),
            ),
          ),
        ),
        PkgSwap(
          child: state.hasFilter
              ? Align(
                  key: ValueKey((state.tanggal, state.status, state.verified)),
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (state.tanggal != null)
                          Chip(
                            label: Text(state.tanggal!),
                            onDeleted: () => notifier.applyFilter(
                              status: state.status,
                              verified: state.verified,
                            ),
                          ),
                        if (state.status != null)
                          Chip(
                            label: Text(
                              StatusPresensi.tryParse(state.status)?.label ??
                                  state.status!,
                            ),
                            onDeleted: () => notifier.applyFilter(
                              tanggal: state.tanggal,
                              verified: state.verified,
                            ),
                          ),
                        if (state.verified != null)
                          Chip(
                            label: Text(state.verified!
                                ? 'Terverifikasi'
                                : 'Belum diverifikasi'),
                            onDeleted: () => notifier.applyFilter(
                              tanggal: state.tanggal,
                              status: state.status,
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (state.loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (state.error != null && (state.items.isEmpty || !state.hasMore))
          Expanded(
            child: ErrorPanel(message: state.error!, onRetry: notifier.refresh),
          )
        else if (state.items.isEmpty)
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.event_busy, size: 48),
                  const SizedBox(height: 12),
                  Text(state.hasFilter ? 'Tidak ada presensi yang sesuai filter.' : 'Belum ada data presensi.'),
                  if (state.hasFilter)
                    TextButton(
                      onPressed: notifier.clearFilter,
                      child: const Text('Bersihkan filter'),
                    ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: PkgRefresh(
              onRefresh: notifier.refresh,
              child: ListView.separated(
                controller: _scrollCtrl,
                itemCount: state.items.length + (state.hasMore ? 1 : 0),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, i) {
                  if (i >= state.items.length) {
                    if (!state.loadingMore) {
                      return TextButton(onPressed: notifier.loadMore,
                          child: Text(state.error == null ? 'Muat lagi' : 'Gagal memuat. Coba lagi'));
                    }
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final p = state.items[i];
                  return PkgStagger(
                    key: ValueKey(p.id), index: i, id: ('presensi', p.id),
                    child: _PresensiTile(
                      presensi: p,
                      canManage: canManage,
                      onEdit: () => context.push('/presensi/${p.id}/edit'),
                      onVerify: () => _verify(p, notifier),
                      onSiswa: p.siswaId == null
                          ? null
                          : () => context.push('/siswa/${p.siswaId}'),
                    ),
                  );
                },
              ),
            ),
          ),
        if (!state.loading && state.items.isNotEmpty)
          Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Menampilkan ${state.items.length} dari ${state.meta.total} baris',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Future<void> _verify(Presensi p, PresensiListController notifier) async {
    if (!_verifying.add(p.id)) return;
    final error = await notifier.verify(p.id).whenComplete(() => _verifying.remove(p.id));
    if (!mounted) return;
    if (error == null) PkgMotion.haptic(context, success: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? 'Presensi ${p.siswaNama} diverifikasi.'),
      ),
    );
  }

  Future<void> _openFilter(
    PresensiListState state,
    PresensiListController notifier,
  ) async {
    var tanggal = state.tanggal;
    var status = state.status;
    var verified = state.verified;

    await showPkgSheet<void>(context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Filter presensi',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 16),
              InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime.tryParse(tanggal ?? '') ?? now,
                    firstDate: DateTime(now.year - 3),
                    lastDate: DateTime(now.year + 1),
                  );
                  if (picked != null) {
                    setSheet(() => tanggal = _ymd(picked));
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Tanggal',
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(tanggal ?? 'Semua tanggal'),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: status,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Status'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Semua')),
                  ...StatusPresensi.values.map(
                    (s) => DropdownMenuItem(
                      value: s.value,
                      child: Text(s.label),
                    ),
                  ),
                ],
                onChanged: (v) => setSheet(() => status = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<bool>(
                initialValue: verified,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Verifikasi'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('Semua')),
                  DropdownMenuItem(value: true, child: Text('Terverifikasi')),
                  DropdownMenuItem(
                      value: false, child: Text('Belum diverifikasi')),
                ],
                onChanged: (v) => setSheet(() => verified = v),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        notifier.clearFilter();
                      },
                      child: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        notifier.applyFilter(
                          tanggal: tanggal,
                          status: status,
                          verified: verified,
                        );
                      },
                      child: const Text('Terapkan'),
                    ),
                  ),
                ],
              ),
            ],
          ),
      ),
    );
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

class _PresensiTile extends StatelessWidget {
  const _PresensiTile({
    required this.presensi,
    required this.canManage,
    required this.onEdit,
    required this.onVerify,
    this.onSiswa,
  });

  final Presensi presensi;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onVerify;
  final VoidCallback? onSiswa;

  @override
  Widget build(BuildContext context) {
    final p = presensi;
    final verified = p.isVerified ?? false;

    return Card(child: ListTile(
      leading: CircleAvatar(backgroundColor: statusColor(p.status).withValues(alpha: .12), child: Icon(
        switch (p.status) {
          'hadir' => Icons.check_circle,
          'terlambat' => Icons.schedule,
          'izin' || 'sakit' => Icons.info_outline,
          _ => Icons.cancel,
        },
        color: statusColor(p.status),
      )),
      title: Row(
        children: [
          Expanded(child: Text(p.siswaNama)),
          PkgSwap(child: verified
              ? Icon(Icons.verified, size: 18, color: Theme.of(context).colorScheme.primary, semanticLabel: 'Terverifikasi')
              : const SizedBox.shrink()),
        ],
      ),
      subtitle: Text(
        '${p.statusLabel} · ${p.tanggalRingkas} · ${p.jamMasuk ?? '-'}'
        '${p.jamKeluar != null ? ' s.d. ${p.jamKeluar}' : ''}'
        '${p.keterangan != null && p.keterangan!.isNotEmpty ? '\n${p.keterangan}' : ''}',
      ),
      isThreeLine: p.keterangan != null && p.keterangan!.isNotEmpty,
      trailing: canManage
          ? PopupMenuButton<String>(
              tooltip: 'Aksi',
              onSelected: (v) => switch (v) {
                'edit' => onEdit(),
                'verify' => onVerify(),
                'siswa' => onSiswa?.call(),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Ubah')),
                if (!verified)
                  const PopupMenuItem(
                      value: 'verify', child: Text('Verifikasi')),
                if (onSiswa != null)
                  const PopupMenuItem(
                      value: 'siswa', child: Text('Buka siswa')),
              ],
            )
          : null,
      onTap: onSiswa,
    ));
  }

  /// Warna status dipakai juga oleh layar statistik.
  static Color statusColor(String status) => switch (status) {
        'hadir' => Colors.green,
        'terlambat' => Colors.orange,
        'izin' => Colors.blue,
        'sakit' => Colors.teal,
        'alpha' => Colors.red,
        _ => Colors.brown,
      };
}

/// Warna per status agar konsisten antara daftar dan grafik statistik.
Color presensiStatusColor(String status) => _PresensiTile.statusColor(status);
