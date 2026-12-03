import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/paginated.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../application/master_tugas_provider.dart';
import '../data/master_tugas_repository.dart';

part 'master_tugas_form.dart';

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
    final result = await ref.read(masterTugasRepositoryProvider).list(page: page);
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

  Future<void> _openForm() async {
    if (_openingForm || _loadingPage != null) return;
    setState(() => _openingForm = true);
    final messenger = ScaffoldMessenger.of(context);
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const _MasterTugasForm()),
    );
    if (!mounted) return;
    setState(() => _openingForm = false);
    if (created != true) return;
    messenger.showSnackBar(const SnackBar(content: Text('Tugas ditambahkan.')));
    await _load();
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
      body: SafeArea(top: false, child: _buildList()),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: busy ? null : _openForm,
        icon: const Icon(Icons.add),
        label: const Text('Tambah tugas'),
      ),
    );
  }

  Widget _buildList() {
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
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: items.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  if (_error != null && !_paginationError) {
                    return ErrorPanel(message: _error!, onRetry: () => _load());
                  }
                  if (items.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Belum ada master tugas.')),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                    child: Text('${page!.meta.total} tugas'),
                  );
                }
                if (index <= items.length) return _TugasCard(items[index - 1]);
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

class _TugasCard extends StatelessWidget {
  const _TugasCard(this.tugas);

  final MasterTugas tugas;

  @override
  Widget build(BuildContext context) {
    final start = tugas.tanggalMulai;
    final end = tugas.tanggalSelesai;
    final dates = [if (start != null) 'Mulai: $start', if (end != null) 'Selesai: $end'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tugas.nama, style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 8,
              children: [
                Chip(
                  avatar: Icon(tugas.isActive ? Icons.check_circle_outline : Icons.pause_circle_outline),
                  label: Text(tugas.isActive ? 'Aktif' : 'Tidak aktif'),
                ),
                Chip(label: Text(_kategoriLabels[tugas.kategori] ?? tugas.kategori)),
                Chip(label: Text('${tugas.poin} poin')),
              ],
            ),
            Text(
              (_jenisLabels[tugas.jenisPenyelesaian] ?? tugas.jenisPenyelesaian) +
                  (tugas.targetKlik == null ? '' : ' · ${tugas.targetKlik} klik'),
            ),
            if (tugas.deskripsi case final String description when description.isNotEmpty)
              Text(description, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (dates.isNotEmpty) Text(dates.join(' · ')),
          ],
        ),
      ),
    );
  }
}
