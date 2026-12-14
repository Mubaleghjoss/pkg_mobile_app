import 'package:dio/dio.dart' show MultipartFile;
import 'package:flutter/material.dart';
import 'admin_pdf_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../../app/navigation/navigation_policy.dart';
import '../../auth/application/auth_controller.dart';
import '../data/admin_materi_repository.dart';
import '../data/materi.dart';

class AdminMateriScreen extends ConsumerStatefulWidget {
  const AdminMateriScreen({super.key, required this.group}) : readOnly = false;
  const AdminMateriScreen.all({super.key}) : group = '', readOnly = true;
  final bool readOnly;
  final String group;
  @override
  ConsumerState<AdminMateriScreen> createState() => _AdminMateriScreenState();
}

class _AdminMateriScreenState extends ConsumerState<AdminMateriScreen> {
  List<MateriFolder> folders = [];
  List<Map<String, dynamic>> items = [];
  bool loading = true, more = false;
  int page = 1;
  String? error;
  AdminMateriRepository get repo => AdminMateriRepository(ref.read(dioProvider));

  @override
  void initState() { super.initState(); Future.microtask(reload); }

  Future<void> reload() async {
    if (!mounted || !NavigationPolicy(ref.read(authControllerProvider)).isAdmin) return;
    setState(() { loading = true; error = null; folders = []; items = []; more = false; });
    try {
      if (widget.readOnly) {
        final result = await repo.list();
        if (!mounted) return;
        setState(() { items = result.items; more = result.hasNext; page = 1; loading = false; });
        return;
      }
      final all = await repo.folders();
      final ids = materiGroupFolderIds(all, widget.group);
      final root = all.where((f) => f.parentId == null && f.name == widget.group).firstOrNull;
      if (root == null || ids.isEmpty) {
        throw Exception('Folder utama ${widget.group} tidak ditemukan atau ambigu. Buka Semua materi untuk melihat arsip.');
      }
      final result = await repo.list(folderId: root.id, group: widget.group);
      if (!mounted) return;
      setState(() { folders = all.where((f) => ids.contains(f.id)).toList(); items = result.items; more = result.hasNext; page = 1; loading = false; });
    } catch (e) { if (mounted) setState(() { error = '$e'.replaceFirst('Exception: ', ''); loading = false; }); }
  }

  Future<void> loadMore() async {
    setState(() => loading = true);
    try {
      final result = widget.readOnly
          ? await repo.list(page: page + 1)
          : await repo.list(
              folderId: folders.firstWhere((f) => f.parentId == null && f.name == widget.group).id,
              group: widget.group,
              page: page + 1,
            );
      if (mounted) setState(() { items.addAll(result.items); page++; more = result.hasNext; loading = false; });
    } catch (e) { if (mounted) setState(() { error = '$e'; loading = false; }); }
  }

  Future<void> editFolder([MateriFolder? folder]) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _FolderForm(folders: folders, folder: folder, group: widget.group)));
    if (changed == true) await reload();
  }

  Future<void> editMateri([Map<String, dynamic>? item]) async {
    try {
      final detail = item == null ? null : await repo.detail(item['id'] as int);
      if (!mounted) return;
      final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _MateriForm(folders: folders, item: detail)));
      if (changed == true) await reload();
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
  }

  Future<void> deactivateItem(Map<String, dynamic> item) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Nonaktifkan materi?'), content: const Text('Lampiran dan data terkait tetap disimpan.'), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Nonaktifkan'))]));
    if (yes != true) return;
    try { await repo.deactivateMateri(item['id'] as int); await reload(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
  }

  Future<void> deleteFolder(MateriFolder folder) async {
    final confirmed = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Hapus folder?'),
      content: Text('Hapus folder ${folder.name}? Folder yang masih berisi tidak dapat dihapus.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus'))],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => loading = true);
    try {
      await repo.deleteFolder(folder.id);
      await reload();
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menghapus folder: ${'$e'.replaceFirst('Exception: ', '')}')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!NavigationPolicy(ref.watch(authControllerProvider)).isAdmin) return const Scaffold(body: Center(child: Text('Akses khusus admin.')));
    return Scaffold(appBar: AppBar(title: Text(widget.readOnly ? 'Semua materi (admin)' : 'Kelola Materi ${widget.group}')), body: RefreshIndicator(onRefresh: reload, child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
      if (widget.readOnly)
        const Text('Hanya baca, termasuk materi nonaktif. Gunakan panel web untuk mengelola arsip.')
      else ...[
        TextButton.icon(
          icon: const Icon(Icons.library_books_outlined),
          label: const Text('Semua materi'),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminMateriScreen.all())),
        ),
      Wrap(spacing: 8, children: [FilledButton.icon(onPressed: loading || folders.isEmpty ? null : () => editMateri(), icon: const Icon(Icons.add), label: const Text('Tambah materi')), OutlinedButton.icon(onPressed: loading || folders.isEmpty ? null : () => editFolder(), icon: const Icon(Icons.create_new_folder_outlined), label: const Text('Tambah folder'))]),
      ],
      if (error != null) ListTile(title: Text(error!), trailing: TextButton(onPressed: reload, child: const Text('Coba lagi'))),
      if (loading) const Center(child: CircularProgressIndicator()),
      const SizedBox(height: 16),
      if (!widget.readOnly) ...[
        const PkgSectionTitle('Folder', icon: Icons.folder_copy_outlined),
        if (!loading && error == null && folders.isEmpty) const Text('Folder belum tersedia.'),
        for (final folder in folders) Card(child: ListTile(
          leading: CircleAvatar(child: Icon(folder.parentId == null ? Icons.folder_special : Icons.folder_outlined)),
          title: Text(folder.name), subtitle: Text(folder.isActive ? 'Aktif' : 'Nonaktif'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.edit_outlined),
            if (folder.parentId != null) IconButton(tooltip: 'Hapus folder', icon: const Icon(Icons.delete_outline), onPressed: loading ? null : () => deleteFolder(folder)),
          ]),
          onTap: loading ? null : () => editFolder(folder),
        )),
        const SizedBox(height: 20),
      ],
      const PkgSectionTitle('Materi', icon: Icons.auto_stories_outlined),
      if (!loading && error == null && items.isEmpty) const ListTile(title: Text('Belum ada materi.')),
      for (final item in items) ListTile(title: Text('${item['judul'] ?? ''}'), subtitle: Text(item['is_active'] == false || item['is_active'] == 0 ? 'Nonaktif' : 'Aktif'), onTap: widget.readOnly ? null : () => editMateri(item), trailing: widget.readOnly ? null : IconButton(tooltip: 'Nonaktifkan', icon: const Icon(Icons.block), onPressed: () => deactivateItem(item))),
      if (more) TextButton(onPressed: loading ? null : loadMore, child: const Text('Muat lagi')),
    ])));
  }
}

class _FolderForm extends ConsumerStatefulWidget {
  const _FolderForm({required this.folders, required this.group, this.folder});
  final List<MateriFolder> folders;
  final String group;
  final MateriFolder? folder;
  @override
  ConsumerState<_FolderForm> createState() => _FolderFormState();
}
class _FolderFormState extends ConsumerState<_FolderForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, description, order;
  int? parent;
  bool active = true, saving = false;
  bool get root => widget.folder?.parentId == null && widget.folder?.name == widget.group;
  @override
  void initState() { super.initState(); final f = widget.folder; name = TextEditingController(text: f?.name); description = TextEditingController(text: f?.description); order = TextEditingController(text: '${f?.sortOrder ?? 0}'); parent = f?.parentId ?? widget.folders.firstWhere((e) => e.parentId == null && e.name == widget.group).id; active = f?.isActive ?? true; }
  @override
  void dispose() { name.dispose(); description.dispose(); order.dispose(); super.dispose(); }
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await AdminMateriRepository(ref.read(dioProvider)).saveFolder({if (!root) 'name': name.text.trim(), if (!root) 'parent_id': parent, 'description': description.text.trim().isEmpty ? null : description.text.trim(), 'sort_order': int.parse(order.text), 'is_active': active}, id: widget.folder?.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) { setState(() => saving = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); } }
  }
  @override
  Widget build(BuildContext context) {
    final excluded = <int>{if (widget.folder != null) widget.folder!.id};
    var n = -1;
    while (n != excluded.length) { n = excluded.length; excluded.addAll(widget.folders.where((f) => excluded.contains(f.parentId)).map((f) => f.id)); }
    return Scaffold(appBar: AppBar(title: Text(widget.folder == null ? 'Tambah folder' : 'Ubah folder')), body: Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
      TextFormField(controller: name, enabled: !root, maxLength: 255, decoration: const InputDecoration(labelText: 'Nama'), validator: (v) => v == null || v.trim().isEmpty ? 'Wajib diisi' : null),
      if (!root) DropdownButtonFormField<int>(initialValue: parent, decoration: const InputDecoration(labelText: 'Folder induk'), items: widget.folders.where((f) => !excluded.contains(f.id)).map((f) => DropdownMenuItem(value: f.id, child: Text(f.name))).toList(), onChanged: (v) => setState(() => parent = v)),
      TextFormField(controller: description, decoration: const InputDecoration(labelText: 'Deskripsi')),
      TextFormField(controller: order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Urutan'), validator: (v) => int.tryParse(v ?? '') == null || int.parse(v!) < 0 ? 'Masukkan angka tidak negatif' : null),
      SwitchListTile(title: const Text('Aktif'), value: active, onChanged: (v) => setState(() => active = v)),
      FilledButton(onPressed: saving ? null : save, child: const Text('Simpan')),
    ])));
  }
}

class _MateriForm extends ConsumerStatefulWidget {
  const _MateriForm({required this.folders, this.item});
  final List<MateriFolder> folders;
  final Map<String, dynamic>? item;
  @override
  ConsumerState<_MateriForm> createState() => _MateriFormState();
}
class _MateriFormState extends ConsumerState<_MateriForm> {
  final form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> fields;
  int? folder;
  MultipartFile? pdf;

  Future<void> selectPdf() async {
    setState(() => saving = true);
    try {
      final file = await pickAdminPdf();
      if (file == null || !mounted) return;
      if (widget.item == null) {
        pdf = file;
        active = false;
        return;
      }
      final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        title: const Text('Unggah atau ganti PDF pertama sekarang?'),
        content: Text('${file.filename}\nBerkas lainnya dan metadata tidak diubah.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Unggah')),
        ],
      ));
      if (!mounted || yes != true) return;
      await AdminMateriRepository(ref.read(dioProvider)).replacePdf(widget.item!['id'] as int, file);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF berhasil diunggah.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
  bool active = true, saving = false;
  @override
  void initState() { super.initState(); final item = widget.item; fields = {for (final key in ['judul', 'deskripsi', 'bulan', 'calendar_date', 'video_url']) key: TextEditingController(text: item?[key]?.toString().split(key == 'bulan' || key == 'calendar_date' ? 'T' : '\u0000').first)}; folder = (item?['materi_folder_id'] as num?)?.toInt() ?? widget.folders.firstWhere((f) => f.parentId == null).id; active = item?['is_active'] != false && item?['is_active'] != 0; }
  @override
  void dispose() { for (final c in fields.values) { c.dispose(); } super.dispose(); }
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await AdminMateriRepository(ref.read(dioProvider)).saveMateri({...fields.map((k, v) => MapEntry(k, v.text.trim().isEmpty ? null : v.text.trim())), 'materi_folder_id': folder, 'is_active': active}, id: (widget.item?['id'] as num?)?.toInt(), pdf: pdf);
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) { setState(() => saving = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); } }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(widget.item == null ? 'Tambah materi' : 'Ubah materi')), body: Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
    OutlinedButton.icon(onPressed: saving ? null : selectPdf, icon: const Icon(Icons.picture_as_pdf),
      label: Text(widget.item == null ? 'Pilih PDF (opsional, maks. 10 MiB)' : 'Unggah / ganti PDF pertama (maks. 10 MiB)')),
    if (pdf != null) ListTile(title: Text(pdf!.filename ?? 'PDF'), subtitle: const Text('Aktifkan setelah unggahan berhasil.'),
      trailing: IconButton(icon: const Icon(Icons.close), onPressed: saving ? null : () => setState(() => pdf = null))),
    for (final entry in [('judul', 'Judul'), ('deskripsi', 'Deskripsi'), ('bulan', 'Bulan (YYYY-MM-DD)'), ('calendar_date', 'Tanggal kalender (YYYY-MM-DD)'), ('video_url', 'URL video')]) TextFormField(controller: fields[entry.$1], maxLength: entry.$1 == 'judul' ? 255 : null, decoration: InputDecoration(labelText: entry.$2), validator: (v) { final s = v?.trim() ?? ''; if (entry.$1 == 'judul' && s.isEmpty) return 'Wajib diisi'; if ((entry.$1 == 'bulan' || entry.$1 == 'calendar_date') && s.isNotEmpty && (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) || DateTime.tryParse(s) == null)) return 'Gunakan YYYY-MM-DD'; if (entry.$1 == 'video_url' && s.isNotEmpty && !(Uri.tryParse(s)?.hasAbsolutePath ?? false)) return 'Masukkan URL lengkap'; return null; }),
    DropdownButtonFormField<int>(initialValue: folder, decoration: const InputDecoration(labelText: 'Folder'), items: widget.folders.map((f) => DropdownMenuItem(value: f.id, child: Text(f.name))).toList(), onChanged: (v) => setState(() => folder = v)),
    SwitchListTile(title: const Text('Aktif'), value: active, onChanged: pdf != null || saving ? null : (v) => setState(() => active = v)),
    FilledButton(onPressed: saving ? null : save, child: const Text('Simpan')),
  ])));
}
