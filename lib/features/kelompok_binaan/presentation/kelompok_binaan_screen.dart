import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../core/network/api_result.dart';
import '../../../core/network/paginated.dart';
import '../../auth/application/auth_controller.dart';
import '../application/kelompok_binaan_provider.dart';
import '../data/kelompok_binaan_repository.dart';

class KelompokBinaanScreen extends ConsumerWidget {
  const KelompokBinaanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (!NavigationPolicy(auth).canManageKelompokBinaan) {
      return Scaffold(
        appBar: AppBar(title: const Text('Kelompok Binaan')),
        body: const Center(child: Text('Hanya admin yang dapat membuka halaman ini.')),
      );
    }
    return _Management(
      key: ObjectKey(auth.session),
      repository: ref.watch(kelompokBinaanRepositoryProvider),
    );
  }
}

class _Management extends StatefulWidget {
  const _Management({super.key, required this.repository});
  final KelompokBinaanRepository repository;

  @override
  State<_Management> createState() => _ManagementState();
}

class _ManagementState extends State<_Management> {
  final _groups = GlobalKey<_PagedSearchState<KelompokBinaan>>();
  final _roster = GlobalKey<_PagedSearchState<SiswaBinaan>>();
  KelompokStatus _status = KelompokStatus.active;
  KelompokBinaan? _selected;
  bool _busy = false;

  KelompokBinaanRepository get repo => widget.repository;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit([KelompokBinaan? group]) => _run(() async {
    final result = await showDialog<ApiResult<KelompokBinaan>>(
      context: context,
      builder: (_) => _EditGroup(repo: repo, group: group),
    );
    if (!mounted || result == null) return;
    if (result.statusCode == 409) {
      setState(() => _selected = null);
      _notice(result.error!);
    } else if (result.data case final updated?) {
      if (group != null) setState(() => _selected = updated);
      if (group == null && _status == KelompokStatus.archived) {
        setState(() => _status = KelompokStatus.active);
      } else {
        _groups.currentState?.reload();
      }
      _notice(group == null ? 'Kelompok dibuat.' : 'Kelompok diperbarui.');
    }
  });

  Future<void> _archive(KelompokBinaan group) => _run(() async {
    if (!await _confirm(context,
      title: 'Arsipkan ${group.nama} (#${group.id})?',
      message: 'Pamong kehilangan akses verifikasi untuk kelompok ini. Anggota tetap terlihat di arsip sampai dipindahkan. Kelompok tidak dapat diaktifkan kembali.',
      action: 'Arsipkan kelompok',
    ) || !mounted) {
      return;
    }
    final result = await repo.archive(group.id);
    if (!mounted) return;
    if (result.data case final archived?) {
      setState(() => _selected = archived);
      _notice('Kelompok diarsipkan.');
    } else {
      _notice(result.error!);
    }
  });

  Future<void> _assign(KelompokBinaan group) => _run(() async {
    final student = await _pick<SiswaBinaan>(context,
      title: 'Pilih siswa lintas kelas',
      hint: 'Cari nama atau NIS',
      fetch: repo.siswa,
      tile: (student, choose) => ListTile(
        title: Text(student.nama),
        subtitle: Text('${_studentInfo(student)}\n${_assignment(student)}'),
        isThreeLine: true,
        enabled: student.kelompokId != group.id,
        onTap: student.kelompokId == group.id ? null : choose,
      ),
    );
    if (!mounted || student == null || student.kelompokId == group.id) return;
    final move = student.kelompokId != null;
    if (!await _confirm(context,
      title: move ? 'Pindahkan ${student.nama}?' : 'Tambahkan ${student.nama}?',
      message: '${_studentInfo(student)}\n${_assignment(student)}\nTujuan: ${group.nama} #${group.id} (Pamong ${group.pamong.name}).\n\nSiswa hanya dapat berada di satu kelompok aktif. Jika pamong berbeda, periksa Atur Binaan terlebih dahulu. Perubahan keanggotaan sejak pencarian akan ditolak.',
      action: move ? 'Pindahkan siswa' : 'Tambahkan siswa',
    ) || !mounted) {
      return;
    }
    final result = await repo.assign(group.id, student.id,
      previousGroup: student.kelompokId, targetPamong: group.pamong.id);
    _finishMembership(result, move ? 'Siswa dipindahkan.' : 'Siswa ditambahkan.');
  });

  Future<void> _remove(KelompokBinaan group, SiswaBinaan student) => _run(() async {
    if (!await _confirm(context,
      title: 'Keluarkan ${student.nama}?',
      message: '${_studentInfo(student)}\nSiswa akan dikeluarkan dari ${group.nama} (#${group.id}). Akses verifikasi Pamong kelompok ini untuk siswa tersebut akan berhenti.',
      action: 'Keluarkan siswa',
    ) || !mounted) {
      return;
    }
    final result = await repo.remove(group.id, student.id);
    _finishMembership(result, 'Daftar anggota diperbarui.');
  });

  void _finishMembership(ApiResult<bool> result, String success) {
    if (!mounted) return;
    if (result.statusCode == 409 || result.statusCode == 404) {
      setState(() => _selected = null);
    } else {
      _roster.currentState?.reload();
    }
    _notice(result.ok ? success : result.error!);
  }

  @override
  Widget build(BuildContext context) {
    final group = _selected;
    return PopScope(
      canPop: group == null && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && group != null) setState(() => _selected = null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(group?.nama ?? 'Kelompok Binaan'),
          leading: group == null ? null : BackButton(onPressed: _busy ? () {} : () => setState(() => _selected = null)),
        ),
        body: SafeArea(
          child: group == null ? _PagedSearch<KelompokBinaan>(
            key: _groups,
            sourceKey: _status,
            hint: 'Cari nama kelompok',
            empty: 'Tidak ada kelompok.',
            fetch: (page, q) => repo.groups(page, q, _status),
            header: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final status in KelompokStatus.values)
                  ChoiceChip(
                    label: Text(switch (status) {
                      KelompokStatus.active => 'Aktif',
                      KelompokStatus.archived => 'Arsip',
                      KelompokStatus.all => 'Semua',
                    }),
                    selected: _status == status,
                    onSelected: _busy ? null : (_) => setState(() => _status = status),
                  ),
                FilledButton.icon(onPressed: _busy ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Buat kelompok')),
              ]),
            ],
            tile: (item) => Card(child: ListTile(
              leading: CircleAvatar(child: Icon(item.archived ? Icons.inventory_2_outlined : Icons.groups_outlined)),
              title: Text(item.nama),
              subtitle: Text('#${item.id} · ${item.archived ? 'Arsip' : 'Aktif'} · Pamong: ${item.pamong.name} · ${item.jumlahAnggota} anggota'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => setState(() => _selected = item),
            )),
          ) : _PagedSearch<SiswaBinaan>(
            key: _roster,
            sourceKey: group.id,
            hint: 'Cari anggota (nama atau NIS)',
            empty: 'Tidak ada anggota yang cocok.',
            fetch: (page, q) => repo.anggota(group.id, page, q),
            header: [
              Card(color: Theme.of(context).colorScheme.primaryContainer, child: ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: Text('Pamong utama: ${group.pamong.name}'),
                subtitle: Text(group.archived ? 'Arsip' : 'Aktif'),
              )),
              if (group.archived)
                const Text('Arsip · Hanya baca. Anggota yang belum dipindahkan tetap ditampilkan.')
              else
                Wrap(spacing: 8, runSpacing: 4, children: [
                  FilledButton.icon(onPressed: _busy ? null : () => _assign(group), icon: const Icon(Icons.person_add_outlined), label: const Text('Tambah atau pindah siswa')),
                  OutlinedButton(onPressed: _busy ? null : () => _edit(group), child: const Text('Edit kelompok')),
                  OutlinedButton(onPressed: _busy ? null : () => _archive(group), child: const Text('Arsipkan')),
                ]),
            ],
            tile: (student) => Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
              title: Text(student.nama),
              subtitle: Text(_studentInfo(student)),
              trailing: group.archived ? null : IconButton(
                tooltip: 'Keluarkan ${student.nama}',
                onPressed: _busy ? null : () => _remove(group, student),
                icon: const Icon(Icons.person_remove_outlined),
              ),
            )),
          ),
        ),
      ),
    );
  }
}

String _studentInfo(SiswaBinaan student) => 'NIS: ${student.nis ?? '—'} · Kelas: ${student.kelas ?? '—'}';
String _assignment(SiswaBinaan student) => student.kelompokId == null
    ? 'Saat ini: Tidak ada kelompok aktif'
    : 'Saat ini: ${student.kelompokNama ?? 'Kelompok'} #${student.kelompokId}';

Future<bool> _confirm(BuildContext context, {
  required String title, required String message, required String action,
}) async => await showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(message),
    scrollable: true,
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
    ],
  ),
) ?? false;

typedef _Fetch<T> = Future<ApiResult<Paginated<T>>> Function(int page, String query);

Future<T?> _pick<T>(BuildContext context, {
  required String title,
  required String hint,
  required _Fetch<T> fetch,
  required Widget Function(T, VoidCallback) tile,
}) => showDialog<T>(
  context: context,
  builder: (context) => Dialog(
    child: SizedBox(
      width: 540,
      height: 580,
      child: _PagedSearch<T>(
        hint: hint,
        empty: 'Tidak ada hasil.',
        fetch: fetch,
        header: [Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          IconButton(tooltip: 'Tutup', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
        ])],
        tile: (item) => tile(item, () => Navigator.pop(context, item)),
      ),
    ),
  ),
);

class _EditGroup extends StatefulWidget {
  const _EditGroup({required this.repo, this.group});
  final KelompokBinaanRepository repo;
  final KelompokBinaan? group;

  @override
  State<_EditGroup> createState() => _EditGroupState();
}

class _EditGroupState extends State<_EditGroup> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.group?.nama);
  PamongBinaan? _pamong;
  ApiResult<KelompokBinaan>? _failure;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _selectPamong() async {
    final selected = await _pick<PamongBinaan>(context,
      title: 'Pilih pamong aktif',
      hint: 'Cari nama pamong',
      fetch: widget.repo.pamong,
      tile: (pamong, choose) => ListTile(title: Text(pamong.name), subtitle: Text('ID: ${pamong.id}'), onTap: choose),
    );
    if (mounted && selected != null) {
      setState(() {
        _pamong = selected;
        _failure = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failure = null;
    });
    final result = await widget.repo.save(id: widget.group?.id, nama: _name.text.trim(), pamongId: _pamong?.id);
    if (!mounted) return;
    if (result.ok || result.statusCode == 409) {
      Navigator.pop(context, result);
    } else {
      setState(() {
        _saving = false;
        _failure = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pamong = _pamong ?? widget.group?.pamong;
    final fields = _failure?.fieldErrors;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.group == null ? 'Buat kelompok' : 'Edit kelompok'),
        scrollable: true,
        content: Form(key: _form, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              enabled: !_saving,
              maxLength: 120,
              decoration: InputDecoration(labelText: 'Nama kelompok', errorText: fields?['nama']?.join(' ')),
              validator: (text) => text == null || text.trim().isEmpty ? 'Isi nama kelompok.' : null,
              onChanged: (_) { if (_failure != null) setState(() => _failure = null); },
            ),
            Text('Pamong utama: ${pamong?.name ?? 'Belum dipilih'}'),
            OutlinedButton(onPressed: _saving ? null : _selectPamong, child: Text(pamong == null ? 'Pilih pamong' : 'Ganti pamong')),
            if (fields?['pamong_id'] case final errors?) Text(errors.join(' ')),
            if (_failure != null && fields?['nama'] == null && fields?['pamong_id'] == null) Text(_failure!.error!),
            if (_saving) const LinearProgressIndicator(),
          ],
        )),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: _saving || pamong == null ? null : _save, child: const Text('Simpan')),
        ],
      ),
    );
  }
}

class _PagedSearch<T> extends StatefulWidget {
  const _PagedSearch({super.key, this.sourceKey, required this.hint, required this.empty, required this.fetch, required this.tile, this.header = const []});
  final Object? sourceKey;
  final String hint;
  final String empty;
  final _Fetch<T> fetch;
  final Widget Function(T) tile;
  final List<Widget> header;

  @override
  State<_PagedSearch<T>> createState() => _PagedSearchState<T>();
}

class _PagedSearchState<T> extends State<_PagedSearch<T>> {
  final _search = TextEditingController();
  String _query = '';
  int _generation = 0;
  int _requestedPage = 1;
  bool _loading = true;
  ApiResult<Paginated<T>>? _result;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant _PagedSearch<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceKey != widget.sourceKey) reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> reload() => _load(1);

  Future<void> _load(int page) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _requestedPage = page;
      _result = null;
    });
    final result = await widget.fetch(page, _query);
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _result = result;
    });
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    _query = _search.text.trim();
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final page = result?.data;
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          ...widget.header,
          const SizedBox(height: 8),
          TextField(
            controller: _search,
            maxLength: 120,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: widget.hint,
              counterText: '',
              suffixIcon: IconButton(tooltip: 'Cari', onPressed: _submit, icon: const Icon(Icons.search)),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          if (_query.isNotEmpty) Text('Hasil untuk: $_query'),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (result?.error case final error?) ...[
            Text(error),
            Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => _load(_requestedPage), child: const Text('Coba lagi'))),
          ],
          if (page != null) ...[
            if (page.items.isEmpty) Text(widget.empty),
            ...page.items.map(widget.tile),
            if (page.meta.lastPage > 1 || page.meta.currentPage > 1)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(tooltip: 'Halaman sebelumnya', onPressed: page.meta.currentPage > 1 ? () => _load(page.meta.currentPage - 1) : null, icon: const Icon(Icons.chevron_left)),
                Text('${page.meta.currentPage} / ${page.meta.lastPage}'),
                IconButton(tooltip: 'Halaman berikutnya', onPressed: page.meta.hasMore ? () => _load(page.meta.currentPage + 1) : null, icon: const Icon(Icons.chevron_right)),
              ]),
          ],
        ],
      ),
    );
  }
}
