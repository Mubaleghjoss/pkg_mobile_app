import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../shared/motion/motion.dart';
import '../../../core/network/paginated.dart';
import '../../karakter/data/karakter_luhur.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../application/master_tugas_provider.dart';
import '../data/master_tugas_repository.dart';

part 'master_tugas_form.dart';
part 'master_tugas_karakter.dart';

const _statusLabels = {
  'all': 'Semua',
  'active': 'Aktif',
  'expired': 'Selesai',
  'scheduled': 'Terjadwal',
  'inactive': 'Nonaktif',
};
const _kategoriLabels = {
  'harian': 'Harian',
  'mingguan': 'Mingguan',
  'bulanan': 'Bulanan',
};
const _jenisLabels = {'checklist': 'Ceklis', 'teks': 'Teks', 'klik': 'Klik'};

/// Layar untuk rute yang sudah dibatasi bagi admin PKG.
class MasterTugasScreen extends ConsumerStatefulWidget {
  const MasterTugasScreen({super.key});
  const MasterTugasScreen.admin({super.key});

  @override
  ConsumerState<MasterTugasScreen> createState() => _MasterTugasScreenState();
}

class _MasterTugasScreenState extends ConsumerState<MasterTugasScreen> {
  Paginated<MasterTugas>? _page;
  String _status = 'all';
  String? _error;
  int? _loadingPage;
  bool _paginationError = false;
  bool _openingForm = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool next = false}) async {
    if (_loadingPage != null || (next && _page?.meta.hasMore != true)) return;
    final page = next ? _page!.meta.currentPage + 1 : 1;
    setState(() {
      _loadingPage = page;
      _error = null;
      _paginationError = false;
    });
    final result = await ref.read(masterTugasRepositoryProvider).list(
      page: page,
      status: _status,
    );
    if (!mounted) return;
    setState(() {
      _loadingPage = null;
      final data = result.data;
      if (data == null) {
        _error = result.error ?? 'Gagal memuat Master Tugas.';
        _paginationError = next;
      } else {
        _page = next ? _page!.merge(data) : data;
      }
    });
  }

  Future<void> _openForm({MasterTugas? edit, bool linkOnly = false}) async {
    if (_openingForm || _loadingPage != null) return;
    setState(() => _openingForm = true);
    final messenger = ScaffoldMessenger.of(context);
    final created = await Navigator.of(context).push<bool>(
      pkgRoute<bool>(context,
        builder: (_) => linkOnly && edit != null
            ? _EditKarakterLink(task: edit)
            : _MasterTugasForm(task: edit),
      ),
    );
    if (!mounted) return;
    setState(() => _openingForm = false);
    if (created != true) return;
    messenger.showSnackBar(SnackBar(
      content: Text(edit == null ? 'Tugas ditambahkan.' : linkOnly
          ? 'Tautan karakter diperbarui.' : 'Tugas diperbarui.'),
    ));
    await _load(); // Muat ulang halaman pertama agar urutan nama tetap dari server.
  }

  @override
  Widget build(BuildContext context) {
    final busy = _loadingPage != null || _openingForm;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Master Tugas PKG'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              for (final option in _statusLabels.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PkgPress(enabled: !busy, child: ChoiceChip(
                    label: Text(option.value),
                    selected: _status == option.key,
                    onSelected: busy ? null : (selected) {
                      if (!selected) return;
                      _status = option.key;
                      _page = null;
                      _load();
                    },
                  )),
                ),
            ]),
          ),
          Expanded(child: PkgSwap(child: KeyedSubtree(
            key: ValueKey((_status, _page == null)), child: _buildList(context),
          ))),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        top: false, minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: PkgPress(enabled: !busy, child: FilledButton.icon(
          onPressed: busy ? null : _openForm,
          icon: const Icon(Icons.add),
          label: const Text('Tambah tugas'),
        )),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final page = _page;
    if (page == null && _loadingPage != null) {
      return const Center(child: CircularProgressIndicator());
    }
    final items = page?.items ?? const <MasterTugas>[];
    final hasMore = page?.meta.hasMore ?? false;
    return Column(
      children: [
        if (page != null && _loadingPage == 1) const LinearProgressIndicator(),
        Expanded(
          child: PkgRefresh(
            onRefresh: _load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              itemCount: items.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  if (_error != null && !_paginationError) {
                    return ErrorPanel(message: _error!, onRetry: () => _load());
                  }
                  if (items.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(child: Text(_status == 'all'
                          ? 'Belum ada master tugas.'
                          : 'Tidak ada tugas dengan status ${_statusLabels[_status]}.')),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                    child: Text('${page!.meta.total} tugas'),
                  );
                }
                if (index <= items.length) {
                  final task = items[index - 1];
                  final busy = _loadingPage != null || _openingForm;
                  return PkgStagger(key: ValueKey(task.id), index: index - 1,
                    id: ('master', task.id), child: _TugasCard(task,
                    onEdit: busy ? null : () => _openForm(edit: task),
                    onLink: busy ? null : () => _openForm(edit: task, linkOnly: true),
                  ));
                }
                if (_paginationError) {
                  return ErrorPanel(
                    message: _error!,
                    onRetry: () => _load(next: true),
                  );
                }
                if (_loadingPage != null && _loadingPage != 1) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (!hasMore) return const SizedBox.shrink();
                return Center(
                  child: OutlinedButton(
                    onPressed: _loadingPage == null ? () => _load(next: true) : null,
                    child: const Text('Muat lebih banyak'),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

String _dateLabel(String raw) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  final date = DateTime.tryParse(raw.split('T').first);
  return date == null ? raw : '${date.day} ${months[date.month - 1]} ${date.year}';
}

class _TugasCard extends StatelessWidget {
  const _TugasCard(this.tugas, {required this.onEdit, required this.onLink});

  final VoidCallback? onLink;

  final MasterTugas tugas;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final start = tugas.tanggalMulai;
    final end = tugas.tanggalSelesai;
    final dates = [if (start != null) 'Mulai: ${_dateLabel(start)}', if (end != null) 'Selesai: ${_dateLabel(end)}'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tugas.nama, style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 8,
              children: [
                Text(_statusLabels[tugas.status] ?? (tugas.isActive ? 'Aktif' : 'Tidak aktif'),
                    style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
                Text(_kategoriLabels[tugas.kategori] ?? tugas.kategori),
                Text('${tugas.poin} poin'),
              ],
            ),
            Text((_jenisLabels[tugas.jenisPenyelesaian] ?? tugas.jenisPenyelesaian) +
                (tugas.targetKlik == null ? '' : ' · ${tugas.targetKlik} klik'),
                style: Theme.of(context).textTheme.bodySmall),
            if (tugas.deskripsi case final String description when description.isNotEmpty)
              Text(description, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (dates.isNotEmpty) Text(dates.join(' · ')),
            Text(tugas.karakterLuhurId == null
                ? 'Belum ditautkan ke karakter'
                : tugas.karakterLabel ?? 'Tertaut ke karakter (ID ${tugas.karakterLuhurId})'),
            Wrap(children: [
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Ubah tugas'),
              ),
              TextButton.icon(
                onPressed: onLink,
                icon: const Icon(Icons.link),
                label: const Text('Ubah tautan karakter'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
