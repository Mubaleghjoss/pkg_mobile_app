import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../auth/application/auth_controller.dart';
import 'kbm_api.dart';

part 'planning.dart';

const _months = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
String _two(int n) => n.toString().padLeft(2, '0');
String _grade(String code) => code.replaceAll('_', ' ').toUpperCase();
String _date(String iso) {
  final day = DateTime.parse(iso);
  const days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
  return '${days[day.weekday - 1]}, ${day.day} ${_months[day.month - 1]}';
}
String _summary(Json row) => '${_date(row['date'])} • ${_grade(row['rombel'])}';
String _slot(Json row) => '${row['start_time']}–${row['end_time']} WIB\nGuru: ${row['teacher'] ?? 'Belum ditentukan'}';

class KbmScreen extends ConsumerWidget {
  const KbmScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final owner = auth.session;
    if (!auth.isAuthenticated || owner == null || owner.kbmRole == null) return const SizedBox.shrink();
    return _Workspace(key: ObjectKey(owner), api: KbmApi(ref.watch(dioProvider),
        ref.watch(sessionStoreProvider), owner));
  }
}

class _Workspace extends ConsumerStatefulWidget {
  const _Workspace({super.key, required this.api});
  final KbmApi api;
  @override
  ConsumerState<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<_Workspace> {
  late final api = widget.api;
  late final owner = api.owner;
  late final locked = owner.isGuru && owner.mustChangePassword;
  int month = DateTime.now().year == 2027 ? DateTime.now().month : 1;
  String group = 'Semua';
  List<Json> sessions = [];
  Json? detail;
  bool planning = false, busy = false;
  String? error;
  final passwords = List.generate(3, (_) => TextEditingController());
  Timer? timer;

  @override
  void initState() {
    super.initState();
    if (!locked) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final c in passwords) { c.dispose(); }
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await task();
    } catch (e) {
      error = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run(() async {
    timer?.cancel();
    sessions = [];
    sessions = await api.sessions('2027-${_two(month)}');
    if (mounted) scheduleReload(sessions);
  });

  void scheduleReload(List<Json> list) {
    timer?.cancel();
    final now = DateTime.now().toUtc();
    final ends = list.where((s) => s['can_submit'] != true)
        .map((s) => DateTime.parse('${s['date']}T${s['end_time']}+07:00'))
        .where((end) => end.isAfter(now)).toList()..sort();
    if (ends.isNotEmpty) {
      timer = Timer(ends.first.difference(now) + const Duration(seconds: 1), () {
        if (detail == null) { load(); } else { open(detail!); }
      });
    }
  }

  Future<void> open(Json row) => run(() async {
    final next = await api.detail(row['id']);
    if (!mounted) return;
    detail = next;
    scheduleReload([next]);
  });

  void back() {
    if (busy) return;
    setState(() { detail = null; planning = false; });
    load();
  }

  void change() => run(() async {
    final values = passwords.map((c) => c.text).toList();
    if (values[0].isEmpty || values[1].length < 8 || values[0] == values[1] || values[1] != values[2]) {
      throw const KbmError('Isi password lama dan ulangi password baru yang berbeda, minimal 8 karakter.');
    }
    final snapshot = await api.store.readSnapshot();
    if (!mounted || snapshot == null || !identical(snapshot.session, owner)) return;
    final result = await ref.read(authRepositoryProvider).changePassword(
        currentPassword: values[0], newPassword: values[1], expected: snapshot);
    if (!result.ok) throw const KbmError('Password belum diubah. Periksa password lama dan ketentuan portal.');
    await api.store.clearIfCurrent(snapshot, onCleared: () {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password diubah. Silakan masuk kembali.')));
      ref.read(authControllerProvider.notifier).onServerRejectedToken();
    });
  });

  @override
  Widget build(BuildContext context) {
    final nested = planning || detail != null;
    return PopScope(
      canPop: !nested,
      onPopInvokedWithResult: (popped, _) { if (!popped && nested) back(); },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: nested ? BackButton(onPressed: back) : owner.isGuru ? null : BackButton(onPressed: () {
            if (context.canPop()) { context.pop(); } else { context.go('/'); }
          }),
          title: Text(planning ? 'Rencana semester' : detail != null ? 'Detail KBM' : owner.isGuru ? 'Ruang Guru' : 'KBM 2027'),
          actions: [
            if (owner.isGuru && !locked && !nested) IconButton(tooltip: 'Perpanjang sesi',
              onPressed: busy ? null : () => run(() async {
                final result = await ref.read(authRepositoryProvider).refresh();
                if (!result.ok) throw const KbmError('Sesi belum dapat diperpanjang.');
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sesi diperpanjang.')));
              }), icon: const Icon(Icons.update)),
            if (owner.isGuru) IconButton(tooltip: 'Keluar', icon: const Icon(Icons.logout),
              onPressed: busy ? null : () => run(ref.read(authControllerProvider.notifier).logout)),
          ],
        ),
        body: SafeArea(child: planning ? _Planning(api: api, close: back) : LayoutBuilder(builder: (_, size) => ListView(
          key: ValueKey(detail?['id']), padding: pkgPagePadding(size.maxWidth, maxWidth: 760),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null) _Warning(error!),
            if (locked) ...[
              const PkgSectionTitle('Ganti password untuk melanjutkan'),
              const Text('Gunakan password berbeda, minimal 8 karakter. Setelah itu, masuk kembali.'),
              for (var i = 0; i < 3; i++) Padding(padding: const EdgeInsets.only(top: 16),
                child: TextField(controller: passwords[i], obscureText: true, enableSuggestions: false,
                  autocorrect: false, decoration: InputDecoration(labelText: const ['Password lama', 'Password baru', 'Ulangi password baru'][i]))),
              FilledButton(onPressed: busy ? null : change, child: const Text('Ganti password')),
            ] else if (detail != null) ...[
              _Lesson(detail!),
              OutlinedButton.icon(onPressed: busy ? null : () => open(detail!),
                  icon: const Icon(Icons.refresh), label: const Text('Periksa akses jurnal')),
              _Journal(key: ValueKey(detail!['id']), api: api, row: detail!),
            ] else ...schedule(),
          ],
        ))),
      ),
    );
  }

  List<Widget> schedule() {
    final visible = sessions.where((s) => group == 'Semua' || _grade(s['rombel']) == group).toList();
    return [
      PkgHero(leading: const Icon(Icons.school_outlined, size: 34), title: 'Jadwal & Jurnal KBM',
          subtitle: '${owner.isGuru ? '${owner.username} • ' : ''}2027 • 90 menit per sesi • WIB'),
      if (owner.kbmRole == 'admin') FilledButton.icon(onPressed: busy ? null : () {
        timer?.cancel();
        setState(() => planning = true);
      }, icon: const Icon(Icons.edit_calendar), label: const Text('Rencanakan semester')),
      Row(children: [Expanded(child: DropdownButton<int>(isExpanded: true, value: month,
          items: [for (int i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text('${_months[i - 1]} 2027'))],
          onChanged: busy ? null : (v) { month = v!; load(); })),
        IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : load, icon: const Icon(Icons.refresh)),
      ]),
      Wrap(spacing: 8, children: [for (final label in ['Semua', 'SMP', 'SMA'])
        ChoiceChip(label: Text(label), selected: group == label, onSelected: (_) => setState(() => group = label))]),
      if (!busy && error == null && visible.isEmpty) const ListTile(leading: Icon(Icons.event_available),
          title: Text('Belum ada sesi untuk pilihan ini.'), subtitle: Text('Coba bulan atau kelas lain.')),
      for (final (index, row) in visible.indexed) PkgStagger(index: index.clamp(0, 5), id: row['id'],
        child: Card(child: ListTile(onTap: busy ? null : () => open(row),
          title: Text(_summary(row)), subtitle: Text('${_slot(row)}\n${row['journal'] != null ? 'Jurnal tersimpan' : row['can_submit'] == true ? 'Isi jurnal' : 'Jurnal belum dibuka'}'),
          trailing: const Icon(Icons.chevron_right)))),
    ];
  }
}

class _Warning extends StatelessWidget {
  const _Warning(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: ListTile(
    leading: const Icon(Icons.info_outline), title: Text(text), textColor: Theme.of(context).colorScheme.error));
}

class _Lesson extends StatelessWidget {
  const _Lesson(this.row);
  final Json row;
  @override
  Widget build(BuildContext context) {
    final units = rows(row['targets']);
    return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(title: Text(_summary(row)), subtitle: Text('${_slot(row)} • 90 menit • Semester ${row['semester']}')),
      // Published schedules can precede planning; empty targets alone do not imply practice.
      if (units.isEmpty) ListTile(title: Text(row['can_submit'] == false
          ? 'Belum ada target materi untuk sesi ini.' : 'Pengulangan / latihan')),
      for (final target in units) ListTile(title: Text('${_grade(target['grade'])} • ${target['title']}'),
          subtitle: Text('${target['category']} • ${target['unit']}')),
    ]));
  }
}

class _Journal extends StatefulWidget {
  const _Journal({super.key, required this.api, required this.row});
  final KbmApi api;
  final Json row;
  @override
  State<_Journal> createState() => _JournalState();
}

class _JournalState extends State<_Journal> {
  late final fields = journalFields[widget.api.owner.kbmRole]!;
  late final values = <String, dynamic>{...?widget.row['journal'] as Json?};
  bool busy = false, saved = false;
  late bool exists = widget.row['journal'] != null;
  bool stale = false;

  @override
  void didUpdateWidget(_Journal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.row, widget.row)) stale = false;
  }
  String? error;

  Future<void> save() async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await widget.api.save(widget.row, values);
      exists = true;
      saved = true;
    } catch (e) {
      error = kbmMessage(e);
      if (e is KbmError && e.status == 409) {
        stale = true;
        error = 'Akses berubah. Periksa akses jurnal kembali sebelum menyimpan.';
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed = !stale && widget.row['can_submit'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PkgSectionTitle('Jurnal saya'),
      if (!allowed) const Text('Jurnal bisa diisi setelah sesi berakhir dan akses dibuka server.'),
      if (widget.api.owner.isGuru) DropdownButton<String>(isExpanded: true,
        hint: const Text('Status pelaksanaan'), value: values['realization_status'],
        items: [for (final entry in realization.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value))],
        onChanged: busy || !allowed ? null : (v) => setState(() { saved = false; values['realization_status'] = v; })),
      for (final field in fields.entries) Padding(padding: const EdgeInsets.only(top: 12),
        child: TextFormField(initialValue: values[field.key], enabled: allowed && !busy,
          minLines: 2, maxLines: 8, maxLength: 2000, decoration: InputDecoration(labelText: field.value),
          onChanged: (text) { values[field.key] = text; if (saved) setState(() => saved = false); })),
      if (error != null) _Warning(error!),
      if (saved) const Text('Jurnal tersimpan.'),
      if (allowed) FilledButton(onPressed: busy ? null : save,
        child: Text(exists ? 'Perbarui jurnal' : 'Simpan jurnal')),
    ]);
  }
}
