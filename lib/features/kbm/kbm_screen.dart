import 'dart:async';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import '../../core/display_text.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../shared/motion/motion.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../auth/application/auth_controller.dart';
import 'kbm_api.dart';

part 'planning.dart';
part 'planning_summary.dart';
part 'academic.dart';
part 'room.dart';
part 'duty.dart';
part 'attendance.dart';
part 'coverage.dart';
part 'evidence.dart';
part 'reports.dart';
part 'reminders.dart';
part 'dashboard.dart';
part 'group_rules.dart';

DateTime get _wib => DateTime.now().toUtc().add(const Duration(hours: 7));
String get _today => _wib.toIso8601String().substring(0, 10);
const _positions = {'quran': 'Al-Qur’an', 'hadits': 'Hadits', 'other': 'Lainnya'};
List<Json> _items(dynamic value) => value is List ? rows(value) : [];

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
String _slot(Json row) {
  final blocks = _items(row['positions']);
  final duration = blocks.fold<int>(0, (n, p) => n + (p['minutes'] as int));
  final visible = List<String>.from(row['grades'] ?? const []);
  final timing = [
    '${row['start_time']}–${row['end_time']} WIB',
    if (row['room'] case {'name': final String name, 'capacity': final int capacity} when operationsEnabled)
      'Ruang $name • maks. $capacity siswa',
    if (blocks.length == 1) '${_positions[blocks.single['pos']]}',
    if (blocks.isNotEmpty) '$duration menit',
    if (visible.isNotEmpty) visible.map(_grade).join(', '),
  ].join(' • ');
  return '$timing\nGuru: ${row['teacher'] ?? 'Belum ditentukan'}';
}

class KbmScreen extends ConsumerWidget {
  const KbmScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final owner = auth.session;
    if (!auth.isAuthenticated || owner == null || owner.isExpired || owner.kbmRole == null) return const SizedBox.shrink();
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
  int month = _wib.year == 2027 ? _wib.month : 1;
  bool shared = false;
  String group = 'Semua';
  String? selectedDate;
  bool calendarOpen = false;
  List<Json> sessions = [];
  Json? detail;
  bool planning = false, reporting = false, attendance = false, busy = false;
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
    final period = '2027-${_two(month)}';
    sessions = shared ? await api.schedule(period) : await api.sessions(period);
    if (!sessions.any((s) => _grade(s['rombel']) == group)) group = 'Semua';
    sessions.sort((a, b) => '${a['date']} ${a['start_time']}'.compareTo('${b['date']} ${b['start_time']}'));
    if (mounted && !shared) scheduleReload(sessions);
  });

  void scheduleReload(List<Json> list) {
    timer?.cancel();
    final now = DateTime.now().toUtc();
    final ends = list.where((s) => s['can_submit'] != true)
        .expand((s) => [if (detail != null && owner.isGuru) s['start_time'], s['end_time']]
            .map((time) => DateTime.parse('${s['date']}T$time+07:00')))
        .where((end) => end.isAfter(now)).toList()..sort();
    if (ends.isNotEmpty) {
      timer = Timer(ends.first.difference(now) + const Duration(seconds: 1), () {
        if (detail == null) { load(); } else { open(detail!); }
      });
    }
  }

  Future<void> open(Json row) => run(() async {
    if (shared) return;
    timer?.cancel();
    late Json next;
    try {
      next = await api.detail(row['id']);
    } on KbmError catch (e) {
      if (e.status == 403 || e.status == 404) { detail = null; sessions = []; }
      rethrow;
    }
    if (!mounted) return;
    detail = next;
    scheduleReload([next]);
  });

  void back() {
    if (busy) return;
    setState(() { detail = null; planning = false; reporting = false; attendance = false; });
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
    final nested = planning || attendance || reporting || detail != null;
    return PopScope(
      canPop: !nested,
      onPopInvokedWithResult: (popped, _) { if (!popped && nested) back(); },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: nested ? BackButton(onPressed: back) : owner.isGuru ? null : BackButton(onPressed: () {
            if (context.canPop()) { context.pop(); } else { context.go('/'); }
          }),
          title: Text(attendance ? 'Presensi guru' : reporting ? 'Laporan KBM' : planning ? 'Rencana semester' : detail != null ? 'Detail KBM' : owner.isGuru ? 'Ruang Guru' : 'KBM 2027'),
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
        body: SafeArea(child: _ReminderPanel(api: api, enabled: !locked, child: attendance ? _Attendance(api) : reporting ? _Reports(api: api, month: month) : planning ? _Planning(api: api, close: back) : LayoutBuilder(builder: (_, size) => ListView(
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
              if (operationsEnabled && _items(detail!['positions']).isNotEmpty &&
                  const {'guru','admin'}.contains(owner.kbmRole))
                _Duty(key: ObjectKey(detail), api: api, lesson: detail!, refresh: back),
              if (_items(detail!['positions']).isNotEmpty)
                _Room(key: ValueKey('room-${detail!['id']}'), api: api, lesson: detail!)
              else _Lesson(detail!),
              OutlinedButton.icon(onPressed: busy ? null : () => open(detail!),
                  icon: const Icon(Icons.refresh), label: const Text('Periksa akses jurnal')),
              _Journal(key: ValueKey(detail!['id']), api: api, row: detail!),
            ] else ...schedule(),
          ],
        )))),
      ),
    );
  }

  List<Widget> schedule() {
    final scoped = sessions.where((s) => group == 'Semua' || _grade(s['rombel']) == group).toList();
    final visible = selectedDate == null ? scoped : scoped.where((s) => s['date'] == selectedDate).toList();
    final today = _today;
    final next = visible.where((s) => (s['date'] as String).compareTo(today) >= 0).firstOrNull;
    return [
      OutlinedButton.icon(onPressed: busy ? null : () {
        timer?.cancel();
        setState(() => reporting = true);
      }, icon: const Icon(Icons.insights), label: const Text('Laporan KBM')),
      if (operationsEnabled && const {'guru','admin'}.contains(owner.kbmRole))
        OutlinedButton.icon(onPressed: busy ? null : () {
          timer?.cancel();
          setState(() => attendance = true);
        }, icon: const Icon(Icons.history), label: const Text('Presensi guru')),
      Wrap(spacing: 8, children: [for (final all in [false, true]) ChoiceChip(
        label: Text(all ? 'Semua jadwal' : owner.kbmRole == 'teacher' ? 'Binaan saya' : 'Sesi saya'),
        selected: shared == all, onSelected: busy ? null : (_) {
          if (shared == all) return;
          shared = all; group = 'Semua'; selectedDate = null; load();
        })]),
      if (shared) const Text('Kalender terbit • hanya jadwal, tanpa jurnal atau nilai.'),
      if (owner.kbmRole == 'admin') FilledButton.icon(onPressed: busy ? null : () {
        timer?.cancel();
        setState(() => planning = true);
      }, icon: const Icon(Icons.edit_calendar), label: const Text('Rencanakan semester')),
      Row(children: [Expanded(child: DropdownButton<int>(isExpanded: true, value: month,
          items: [for (int i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text('${_months[i - 1]} 2027'))],
          onChanged: busy ? null : (v) { month = v!; selectedDate = null; load(); })),
        IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : load, icon: const Icon(Icons.refresh)),
      ]),
      Wrap(spacing: 8, children: [for (final label in {'Semua', for (final s in sessions) _grade(s['rombel'])})
        ChoiceChip(label: Text(label), selected: group == label, onSelected: busy ? null : (_) => setState(() {
          if (group != label) selectedDate = null;
          group = label;
        }))]),
      if (!busy && error == null) _ScheduleDashboard(
        scoped: scoped, visible: visible, today: today, month: month, shared: shared,
        selected: selectedDate, expanded: calendarOpen,
        toggle: () => setState(() => calendarOpen = !calendarOpen),
        select: (date) => setState(() { selectedDate = date; calendarOpen = false; }),
      ),
      if (!busy && error == null && visible.isEmpty) ListTile(leading: const Icon(Icons.event_available),
          title: const Text('Belum ada sesi untuk pilihan ini.'),
          subtitle: Text(selectedDate == null ? 'Coba bulan atau kelas lain.' : 'Pilih tanggal lain atau tampilkan semua tanggal.')),
      if (next != null) ...[
        PkgSectionTitle(next['date'] == today ? 'Hari ini' : 'Berikutnya bulan ini'),
        for (final row in visible.where((s) => s['date'] == next['date'])) tile(row, true),
        if (visible.any((s) => s['date'] != next['date'])) const PkgSectionTitle('Tanggal lain'),
      ],
      for (final row in visible.where((s) => s['date'] != next?['date'])) tile(row, false),
    ];
  }

  Widget tile(Json row, bool highlight) {
    final colors = Theme.of(context).colorScheme;
    final status = row['journal'] != null ? 'Jurnal tersimpan' : row['can_submit'] == true ? 'Isi jurnal' :
        row['can_submit'] == false ? 'Jurnal belum dibuka' : null;
    return Card.outlined(key: ValueKey(row['id']),
      color: highlight ? colors.secondaryContainer : colors.surfaceContainerLow,
      child: ListTile(onTap: shared || busy ? null : () => open(row),
        textColor: highlight ? colors.onSecondaryContainer : colors.onSurface,
        iconColor: highlight ? colors.onSecondaryContainer : colors.onSurfaceVariant,
        title: Text(_summary(row)),
        subtitle: Text(shared || status == null ? _slot(row) : '${_slot(row)}\n$status'),
        trailing: shared ? null : const Icon(Icons.chevron_right)));
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.row, {this.room});
  final Json row;
  final _RoomState? room;

  @override
  Widget build(BuildContext context) {
    final targets = _items(row['targets']);
    var time = DateTime.parse('${row['date']}T${row['start_time']}Z');
    String clock() => '${_two(time.hour)}:${_two(time.minute)}';
    final blocks = <Widget>[];
    for (final p in _items(row['positions'])) {
      final pos = p['pos'];
      final start = clock();
      time = time.add(Duration(minutes: p['minutes']));
      final units = targets.where((t) => t['pos'] == pos);
      final classes = row['grades'] is List ? List<String>.from(row['grades']) :
          (<String>{for (final t in units) t['grade'], ...List<String>.from(p['review_grades'] ?? [])}.toList()..sort());
      blocks.add(ExpansionTile(title: Text('$start–${clock()} WIB • ${_positions[pos]}'),
        subtitle: Text('${p['minutes']} menit • ${classes.map(_grade).join(', ')}'),
        children: [for (final grade in classes) ...[
          ListTile(title: Text(_grade(grade)), subtitle: Text(units.any((t) => t['grade'] == grade)
              ? units.where((t) => t['grade'] == grade).map(_unit).join('\n') : 'Pengulangan / latihan')),
          if (room != null) room!.delivery(grade, pos),
        ]]));
    }
    return Column(children: [...blocks,
      for (final t in targets.where((t) => t['pos'] == null)) ListTile(
        title: Text('Referensi • ${_grade(t['grade'])}'), subtitle: Text(_unit(t))),
    ]);
  }

  static String _unit(Json t) {
    final portion = t['portion'];
    return [
      displayText('${t['title']}'), if (t['unit'] != null && displayText('${t['unit']}') != displayText('${t['title']}')) displayText('${t['unit']}'),
      if (t['part'] != null) 'bagian ${t['part']}',
      if (portion is List && portion.length == 3) 'porsi ${portion[1] - portion[0]}/${portion[2]}',
    ].join(' • ') + _academicText(t, guide: t['key'] != null);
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
  const _Lesson(this.row, {super.key, this.room, this.controls});
  final Widget? controls;
  final Json row;
  final _RoomState? room;
  @override
  Widget build(BuildContext context) {
    final units = rows(row['targets']);
    return Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(title: Text(_summary(row)), subtitle: Text('${_slot(row)} • Semester ${row['semester']}')),
      ?controls,
      // Published schedules can precede planning; empty targets alone do not imply practice.
      if (_items(row['positions']).isNotEmpty) _Timeline(row, room: room)
      else if (units.isEmpty) ListTile(title: Text(row['can_submit'] == false
          ? 'Belum ada target materi untuk sesi ini.' : 'Pengulangan / latihan'))
      else for (final target in units) ListTile(title: Text(displayText('${_grade(target['grade'])} • ${target['title']}')),
          subtitle: Text(displayText('${target['category']} • ${target['unit']}') + _academicText(target, guide: target['key'] != null))),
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

class _JournalState extends State<_Journal> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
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
    super.build(context);
    final allowed = !stale && widget.row['can_submit'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PkgSectionTitle(widget.api.owner.kbmRole == 'teacher' ? 'Observasi & tindak lanjut saya' : 'Jurnal saya'),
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
