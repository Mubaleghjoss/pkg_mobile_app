import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../app/navigation/navigation_policy.dart';
import '../../auth/application/auth_controller.dart';
import '../data/doa_repository.dart';

class DoaScreen extends ConsumerStatefulWidget {
  const DoaScreen({super.key});
  @override
  ConsumerState<DoaScreen> createState() => _DoaScreenState();
}

class _DoaScreenState extends ConsumerState<DoaScreen> {
  final search = TextEditingController();
  Timer? debounce;
  List<Doa> items = [];
  int page = 0, generation = 0;
  bool loading = false, hasNext = true;
  String? error;
  @override
  void initState() { super.initState(); Future.microtask(refresh); }
  @override
  void dispose() { debounce?.cancel(); search.dispose(); super.dispose(); }
  Future<void> refresh() async {
    generation++;
    setState(() { items = []; page = 0; hasNext = true; loading = false; error = null; });
    await load();
  }
  Future<void> load() async {
    if (loading || !hasNext) return;
    final request = generation;
    setState(() { loading = true; error = null; });
    try {
      final result = await DoaRepository(ref.read(dioProvider)).list(query: search.text.trim(), page: page + 1);
      if (!mounted || request != generation) return;
      setState(() { items.addAll(result.items); page++; hasNext = result.hasNext; loading = false; });
    } catch (e) {
      if (!mounted || request != generation) return;
      setState(() { error = e.toString().replaceFirst('Exception: ', ''); loading = false; });
    }
  }
  Future<void> open(Doa item) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => DoaDetailScreen(id: item.id)));
    if (changed == true && mounted) await refresh();
  }
  Future<void> create() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const DoaFormScreen()));
    if (changed == true && mounted) await refresh();
  }
  @override
  Widget build(BuildContext context) {
    final admin = NavigationPolicy(ref.watch(authControllerProvider)).isAdmin;
    return Scaffold(appBar: AppBar(title: const Text('Doa')), floatingActionButton: admin ? FloatingActionButton(onPressed: create, child: const Icon(Icons.add)) : null,
      body: Column(children: [Padding(padding: const EdgeInsets.all(16), child: TextField(controller: search, decoration: const InputDecoration(labelText: 'Cari doa', prefixIcon: Icon(Icons.search)), onChanged: (_) { debounce?.cancel(); debounce = Timer(const Duration(milliseconds: 350), refresh); })),
      Expanded(child: RefreshIndicator(onRefresh: refresh, child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        for (final item in items) ListTile(title: Text(item.judul), trailing: const Icon(Icons.chevron_right), onTap: () => open(item)),
        if (!loading && error == null && items.isEmpty) const ListTile(title: Text('Tidak ada doa.')),
        if (error != null) ListTile(title: Text(error!), trailing: TextButton(onPressed: load, child: const Text('Coba lagi'))),
        if (loading) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
        if (!loading && error == null && hasNext && items.isNotEmpty) TextButton(onPressed: load, child: const Text('Muat lagi')),
      ]))) ]));
  }
}

class DoaDetailScreen extends ConsumerStatefulWidget {
  const DoaDetailScreen({super.key, required this.id});
  final int id;
  @override
  ConsumerState<DoaDetailScreen> createState() => _DoaDetailScreenState();
}
class _DoaDetailScreenState extends ConsumerState<DoaDetailScreen> {
  late Future<Doa> future;
  bool changed = false, deleting = false, allowResultPop = false;

  void popWithRefresh() {
    if (allowResultPop) return;
    setState(() => allowResultPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  void initState() { super.initState(); future = DoaRepository(ref.read(dioProvider)).get(widget.id); }
  void reload() => setState(() { future = DoaRepository(ref.read(dioProvider)).get(widget.id); });
  Future<void> edit(Doa item) async {
    final result = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => DoaFormScreen(item: item)));
    if (result == true && mounted) { changed = true; reload(); }
  }
  Future<void> remove() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Hapus doa?'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus'))]));
    if (confirmed != true || !mounted) return;
    setState(() => deleting = true);
    try { await DoaRepository(ref.read(dioProvider)).delete(widget.id); if (mounted) popWithRefresh(); }
    catch (e) { if (mounted) { setState(() => deleting = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } }
  }
  @override
  Widget build(BuildContext context) {
    final admin = NavigationPolicy(ref.watch(authControllerProvider)).isAdmin;
    return PopScope<bool>(canPop: !changed || allowResultPop, onPopInvokedWithResult: (didPop, _) { if (!didPop && changed) popWithRefresh(); }, child: Scaffold(appBar: AppBar(title: const Text('Detail Doa')), body: FutureBuilder<Doa>(future: future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${snapshot.error}'), TextButton(onPressed: reload, child: const Text('Coba lagi'))]));
      final item = snapshot.data!;
      return ListView(padding: const EdgeInsets.all(16), children: [Text(item.judul, style: Theme.of(context).textTheme.headlineSmall), const SizedBox(height: 24), Text(item.arab, textDirection: TextDirection.rtl, style: Theme.of(context).textTheme.headlineMedium), for (final entry in [('Latin', item.latin), ('Terjemahan', item.arti), ('Sumber / keterangan', item.keterangan)]) if (entry.$2 != null && entry.$2!.trim().isNotEmpty) ...[const SizedBox(height: 24), Text(entry.$1, style: Theme.of(context).textTheme.titleMedium), Text(entry.$2!)], if (admin) ...[const SizedBox(height: 24), FilledButton(onPressed: deleting ? null : () => edit(item), child: const Text('Ubah')), TextButton(onPressed: deleting ? null : remove, child: const Text('Hapus'))]]);
    })));
  }
}

class DoaFormScreen extends ConsumerStatefulWidget {
  const DoaFormScreen({super.key, this.item});
  final Doa? item;
  @override
  ConsumerState<DoaFormScreen> createState() => _DoaFormScreenState();
}
class _DoaFormScreenState extends ConsumerState<DoaFormScreen> {
  final key = GlobalKey<FormState>();
  late final Map<String, TextEditingController> fields;
  bool saving = false;
  @override
  void initState() { super.initState(); final d = widget.item; fields = {'judul': TextEditingController(text: d?.judul), 'arab': TextEditingController(text: d?.arab), 'latin': TextEditingController(text: d?.latin), 'arti': TextEditingController(text: d?.arti), 'keterangan': TextEditingController(text: d?.keterangan)}; }
  @override
  void dispose() { for (final c in fields.values) { c.dispose(); } super.dispose(); }
  Future<void> save() async {
    if (!key.currentState!.validate()) return;
    setState(() => saving = true);
    try { await DoaRepository(ref.read(dioProvider)).save(fields.map((k, v) => MapEntry(k, v.text.trim().isEmpty ? null : v.text.trim())), id: widget.item?.id); if (mounted) Navigator.pop(context, true); }
    catch (e) { if (mounted) { setState(() => saving = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')))); } }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(widget.item == null ? 'Tambah Doa' : 'Ubah Doa')), body: Form(key: key, child: ListView(padding: const EdgeInsets.all(16), children: [for (final entry in [('judul', 'Judul'), ('arab', 'Arab'), ('latin', 'Latin'), ('arti', 'Terjemahan'), ('keterangan', 'Sumber / keterangan')]) Padding(padding: const EdgeInsets.only(bottom: 16), child: TextFormField(controller: fields[entry.$1], maxLength: entry.$1 == 'judul' ? 255 : 20000, maxLines: entry.$1 == 'judul' ? 1 : 4, textDirection: entry.$1 == 'arab' ? TextDirection.rtl : null, decoration: InputDecoration(labelText: entry.$2), validator: (v) => (entry.$1 == 'judul' || entry.$1 == 'arab') && (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null)), FilledButton(onPressed: saving ? null : save, child: Text(saving ? 'Menyimpan…' : 'Simpan'))])));
}
