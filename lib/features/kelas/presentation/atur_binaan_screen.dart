import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../core/network/api_result.dart';
import '../../../core/network/paginated.dart';
import '../../../core/storage/session_store.dart';
import '../../auth/application/auth_controller.dart';
import '../application/atur_binaan_provider.dart';
import '../data/atur_binaan_repository.dart';
import '../domain/binaan.dart';
import 'kelas_screen.dart';

class AturBinaanScreen extends ConsumerWidget {
  const AturBinaanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (!NavigationPolicy(auth).canManageBinaan) {
      return Scaffold(
        appBar: AppBar(title: const Text('Atur Binaan')),
        body: const Center(child: Text('Hanya admin yang dapat mengatur binaan.')),
      );
    }
    return _Editor(key: ObjectKey(auth.session), session: auth.session!,
      repository: ref.watch(aturBinaanRepositoryProvider));
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.session, required this.repository});

  final AuthSession session;
  final AturBinaanRepository repository;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  int _generation = 0;
  int _requestedPage = 1;
  BinaanPamong? _selected;
  BinaanFilter _filter = BinaanFilter.all;
  List<BinaanPamong> _pamong = [];
  List<BinaanCandidate> _siswa = [];
  PageMeta? _meta;
  bool _loading = true;
  bool _saving = false;
  bool _blocked = false;
  String? _lookupError;
  String? _mutationMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_load(1));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _sameAdmin {
    if (!mounted) return false;
    final auth = ref.read(authControllerProvider);
    return identical(auth.session, widget.session) && NavigationPolicy(auth).canManageBinaan;
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    setState(() {
      _generation++;
      _loading = true;
      _mutationMessage = null;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(1));
  }

  void _select(BinaanPamong? pamong) {
    _search.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _selected = pamong;
      _filter = BinaanFilter.all;
      _mutationMessage = null;
    });
    unawaited(_load(1));
  }

  Future<void> _load(int page) async {
    if (_blocked || !_sameAdmin) return;
    _debounce?.cancel();
    final generation = ++_generation;
    if (page != _requestedPage && _scroll.hasClients) _scroll.jumpTo(0);
    final pamong = _selected;
    final query = _search.text;
    setState(() {
      _requestedPage = page;
      _loading = true;
      _lookupError = null;
    });
    if (pamong == null) {
      await _applyLookup(widget.repository.pamong(page, query), generation,
        (data) => _pamong = data.items);
    } else {
      await _applyLookup(widget.repository.siswa(pamong.pamongId, page, query, filter: _filter),
        generation, (data) => _siswa = data.items);
    }
  }

  Future<void> _applyLookup<T>(Future<ApiResult<Paginated<T>>> request,
    int generation, void Function(Paginated<T>) apply,
  ) async {
    final result = await request;
    if (!_sameAdmin || generation != _generation) return;
    final data = result.data;
    if (data == null && _stalePamong(result)) {
      _resetPamong(_error(result));
      return;
    }
    setState(() {
      _loading = false;
      if (data != null) {
        _meta = data.meta;
        apply(data);
      } else {
        _lookupError = _error(result);
        _blocked = result.isForbidden || result.isUnauthorized;
      }
    });
  }

  bool _stalePamong(ApiResult<dynamic> result) => _selected != null &&
      result.isValidationError && (result.fieldErrors?.containsKey('pamong_id') ?? false);

  void _resetPamong(String message) {
    _select(null);
    setState(() => _mutationMessage = message);
  }

  String _error(ApiResult<dynamic> result) {
    if (result.isUnauthorized) return 'Sesi berakhir. Silakan masuk kembali.';
    if (result.isForbidden) return 'Anda tidak memiliki izin untuk mengatur binaan.';
    final fields = result.fieldErrors?.values.expand((messages) => messages).join(' ');
    if (result.isValidationError && fields != null && fields.isNotEmpty) return fields;
    return result.error ?? 'Permintaan gagal.';
  }

  Future<void> _confirm(BinaanPamong pamong, BinaanCandidate siswa) async {
    if (!_sameAdmin || _loading || _saving || _blocked) return;
    final moving = siswa.owners.keys.any((id) => id != pamong.pamongId);
    final action = moving ? 'Pindahkan binaan' : siswa.isAssigned ? 'Akhiri binaan' : 'Tambah binaan';
    final generation = _generation;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('$action?'),
      scrollable: true,
      content: Text('${siswa.nama} (NIS ${siswa.nis})\n'
        '${moving ? 'Saat ini: ${siswa.owners.values.join(', ')}.\nAkhiri semua binaan lain dan tetapkan hanya ' : 'Pamong: '}'
        '${pamong.nama} (@${pamong.username}).\nAkses verifikasi tugas PKG tidak berubah.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ));
    if (confirmed != true || !_sameAdmin || _saving || _blocked || generation != _generation) return;
    setState(() {
      _saving = true;
      _mutationMessage = null;
    });
    final result = moving
        ? await widget.repository.updatePair(pamong.pamongId, siswa.id,
            BinaanOperation.move, expectedOwners: siswa.owners.keys.toList())
        : await widget.repository.updatePair(pamong.pamongId, siswa.id,
            siswa.isAssigned ? BinaanOperation.end : BinaanOperation.add);
    if (!_sameAdmin) return;
    final pair = result.data;
    setState(() {
      _saving = false;
      _blocked = result.isForbidden || result.isUnauthorized;
      _mutationMessage = result.statusCode == 409 ? 'Data berubah. Periksa pamong saat ini sebelum mencoba lagi.'
          : pair == null ? _error(result) : !pair.changed
          ? 'Pasangan sudah dalam status yang diminta.' : moving ? 'Binaan dipindahkan.'
          : pair.isAssigned ? 'Binaan ditambahkan.' : 'Binaan diakhiri.';
    });
    if (pair != null || result.statusCode == 409) {
      ref.invalidate(binaanPamongIndexProvider);
      ref.invalidate(siswaBinaanProvider);
      ref.invalidate(siswaKelasSekolahProvider);
      await _load(_requestedPage);
    } else if (_stalePamong(result)) {
      _resetPamong(_error(result));
    } else if (result.isValidationError && (result.fieldErrors?.containsKey('siswa_id') ?? false)) {
      await _load(_requestedPage);
    }
  }

  Widget _studentCard(BinaanPamong pamong, BinaanCandidate item) {
    final group = item.groupOwner;
    final moving = item.owners.keys.any((id) => id != pamong.pamongId);
    final conflict = item.owners.length > 1 ||
        (group != null && item.owners.keys.any((id) => id != group.id));
    final blocked = group != null && group.id != pamong.pamongId && (moving || !item.isAssigned);
    final action = moving ? (item.isAssigned ? 'Pertahankan di sini' : 'Pindahkan')
        : item.isAssigned ? 'Akhiri' : 'Tambah';
    final theme = Theme.of(context);
    return Card.outlined(child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(item.nama, style: theme.textTheme.titleMedium),
        Text('NIS ${item.nis} · ${binaanGrade(item.schoolGrade)}'),
        if (conflict) Text('Konflik binaan', style: TextStyle(color: theme.colorScheme.error)),
        Text(item.owners.isEmpty ? (item.isAssigned ? 'Dibina di sini' : 'Belum dibina')
            : 'Pamong: ${item.owners.entries.map((e) => '${e.value} (#${e.key})').join(', ')}'),
        if (group != null) Text('Pamong kelompok: ${group.name}'),
        if (blocked) const Text('Lepaskan dari Kelompok Binaan terlebih dahulu.')
        else Align(alignment: Alignment.centerRight, child: Semantics(
          label: '${item.nama}, NIS ${item.nis}',
          child: TextButton.icon(onPressed: _saving ? null : () => _confirm(pamong, item),
            icon: Icon(moving ? Icons.swap_horiz : item.isAssigned ? Icons.person_remove_outlined : Icons.person_add_outlined),
            label: Text(action)),
        )),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pamong = _selected;
    final meta = _meta;
    final index = pamong == null ? null : ref.watch(binaanPamongIndexProvider(''));
    final count = index?.whenOrNull(data: (data) {
      for (final row in data.items) {
        if (row.pamongId == pamong!.pamongId) return row.jumlahBinaan;
      }
      return 0;
    });
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Atur Binaan')),
        body: SafeArea(child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          children: [
            if (pamong == null) Text('Pilih pamong', style: Theme.of(context).textTheme.titleLarge),
            const Text('Satu generus hanya boleh dibina satu pamong.'),
            if (pamong != null) ...[
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                tileColor: Theme.of(context).colorScheme.secondaryContainer,
                title: Text('Pamong terpilih\n${pamong.nama} · @${pamong.username}'),
                subtitle: Text(count == null ? 'Jumlah binaan: ${index!.hasError ? 'tidak tersedia' : 'memuat…'}' : '$count generus binaan'),
                trailing: TextButton(onPressed: _saving || _blocked ? null : () => _select(null), child: const Text('Ganti pamong')),
              ),
              ExpansionTile(
                key: ValueKey(pamong.pamongId),
                title: const Text('Lihat data binaan saat ini'),
                children: [DaftarSiswaBinaan(pamongId: pamong.pamongId)],
              ),
            ],
            if (_mutationMessage != null)
              Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                child: Semantics(liveRegion: true, child: Text(_mutationMessage!))),
            if (!_blocked) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                enabled: !_saving,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: pamong == null ? 'Cari nama atau username pamong' : 'Cari nama atau NIS lintas kelas',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  counterText: '',
                ),
                onChanged: _searchChanged,
              ),
              if (pamong != null) Wrap(spacing: 6, children: [
                for (final filter in BinaanFilter.values)
                  ChoiceChip(label: Text(filter.label), selected: _filter == filter,
                    onSelected: _saving ? null : (_) {
                      setState(() => _filter = filter);
                      unawaited(_load(1));
                    }),
              ]),
            ],
            if (_loading || _saving) const LinearProgressIndicator(),
            if (_lookupError != null) ...[
              ListTile(title: Text(_lookupError!)),
              if (!_blocked) TextButton(onPressed: () => _load(_requestedPage), child: const Text('Coba lagi')),
            ],
            if (!_blocked && !_loading && _lookupError == null) ...[
              if (pamong == null) ...[
                if (_pamong.isEmpty) const ListTile(title: Text('Tidak ada pamong yang cocok.')),
                for (final item in _pamong) ListTile(
                  title: Text(item.nama),
                  subtitle: Text('${item.username} · ${item.jumlahBinaan} generus'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _select(item),
                ),
              ] else ...[
                if (_siswa.isEmpty) const ListTile(title: Text('Tidak ada generus aktif yang cocok.')),
                for (final item in _siswa) _studentCard(pamong, item),
              ],
              if (meta != null && meta.lastPage > 1) Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(tooltip: 'Halaman sebelumnya',
                    onPressed: _saving || meta.currentPage <= 1 ? null : () => _load(meta.currentPage - 1),
                    icon: const Icon(Icons.chevron_left)),
                  Text('${meta.currentPage} / ${meta.lastPage}'),
                  IconButton(tooltip: 'Halaman berikutnya',
                    onPressed: _saving || !meta.hasMore ? null : () => _load(meta.currentPage + 1),
                    icon: const Icon(Icons.chevron_right)),
                ],
              ),
            ],
          ],
        )),
      ),
    );
  }
}
