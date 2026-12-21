part of 'kbm_screen.dart';

class _Room extends StatefulWidget {
  const _Room({super.key, required this.api, required this.lesson});
  final KbmApi api;
  final Json lesson;
  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  Json? report;
  String? error;
  bool busy = true;
  String get id => widget.lesson['id'];
  String get role => widget.api.owner.kbmRole!;
  bool get writable => !busy && role == 'guru' && report?['can_write'] == true;
  bool get staff => role == 'guru' || role == 'admin';
  int generation = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(_Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lesson != widget.lesson && !busy) reload();
  }

  Future<void> reload({Future<void> Function()? save}) async {
    if (busy && save != null) return;
    setState(() { busy = true; error = null; });
    String? feedback;
    if (save != null) {
      try {
        await save();
        feedback = 'Tersimpan.';
      } catch (e) {
        feedback = e is KbmError && e.status == 409
            ? 'Sesi belum dibuka atau data berubah. Periksa catatan terbaru.'
            : 'Belum dapat dipastikan tersimpan. Periksa data sebelum mengulang.';
      }
    }
    if (!mounted) return;
    try {
      final result = await widget.api.report(id);
      if (role == 'siswa' && _items(result['students']).length > 1) {
        throw const KbmError('Progres pribadi tidak tersedia.');
      }
      report = result;
    } catch (e) {
      report = null;
      error = kbmMessage(e);
    } finally {
      if (mounted) {
        setState(() { busy = false; generation++; });
        if (feedback != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(feedback)));
        }
      }
    }
  }

  Widget delivery(String grade, String pos) {
    bool matches(Json d) => d['grade'] == grade && d['pos'] == pos;
    final d = _items(report?['deliveries']).where(matches).firstOrNull;
    if (d == null) return const SizedBox.shrink();
    final previous = staff ? (_items(report?['previous']).where(matches).firstOrNull?['handover']) : null;
    final percent = d['percent'];
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (previous != null) Text(displayText('Pesan sebelumnya: $previous')),
        Text(percent == null ? 'Belum dilaporkan' : 'Tersampaikan $percent%'),
        _kbmProgress('Materi tersampaikan • ${_grade(grade)}', percent, 100),
        if (staff && d['notes'] != null) Text(displayText('Catatan: ${d['notes']}')),
        if (staff && d['handover'] != null) Text(displayText('Pesan berikutnya: ${d['handover']}')),
        if (writable) ExpansionTile(tilePadding: EdgeInsets.zero,
          title: Text('Catat ${_positions[pos]} • ${_grade(grade)}'),
          children: [_Delivery(key: ValueKey('$generation-$grade-$pos'), data: d,
            submit: (percent, notes, handover) => reload(save: () =>
              widget.api.deliver(id, grade, pos, percent, notes, handover)))]),
        const Divider(),
      ]));
  }

  Widget student(Json s) {
    final presence = s['presence'];
    final name = '${s['name']} • ${_grade(s['grade'])}';
    final targets = _items(report?['targets']).where((t) => t['grade'] == s['grade'] &&
        t['key'] is String && (t['key'] as String).trim().isNotEmpty);
    final children = <Widget>[
      if (writable && presence == null && widget.lesson['date'] == _today)
        _Choice(key: ValueKey('presence-$generation-${s['student']}'),
          title: 'Presensi harian • $name', options: const ['hadir', 'terlambat', 'izin', 'sakit', 'alpha'],
          submit: (value) => reload(save: () => widget.api.attend(id, s['student'], value))),
      if (targets.isEmpty) const Text('Tidak ada target penilaian.'),
      for (final r in _items(s['ratings']))
        if (targets.where((t) => t['key'] == r['target']).firstOrNull case final Json target)
          Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${_positions[target['pos']]} • ${displayText(target['title'])}${_academicText(target,guide:false)}'),
            Text(r['rating'] == null ? 'Belum dinilai' : 'Nilai sesi ini: ${r['rating']}/5'),
            if (operationsEnabled) ...[
              ..._evidence(r, target:target, act: writable && r['tasks'] is List && r['assessment'] is String ? (task) => reload(save: () =>
                widget.api.evidence(id, s['student'], r['target'], assessment:r['assessment'], task:task)) : null),
              if (writable && (r['tasks'] is List || target['rubric_guide'] is Json))
                _Rubric(key:ValueKey((generation,s['student'],r['target'])),target:target,
                  title:'$name • ${displayText(target['title'])}', submit:(values) => reload(save: () =>
                widget.api.evidence(id, s['student'], r['target'], rubric:values))),
              if (writable && r['rating'] != null) const Text('Mengubah atau menghapus nilai mengganti daftar tugas.'),
            ],
            if (writable) _Choice(key: ValueKey('$generation-${s['student']}-${r['target']}'),
              title: '$name • ${displayText(target['title'])}',
              options: ['1', '2', '3', '4', '5', if (r['rating'] != null) 'Hapus'],
              submit: (value) => reload(save: () => widget.api.assess(id, s['student'], r['target'],
                int.tryParse(value), verified: true))),
            if (_items(r['history']).isNotEmpty) ExpansionTile(title: const Text('Riwayat nilai'), children: [
              for (final h in _items(r['history']).reversed)
                ListTile(title: Text('${h['rating'] ?? 'Dihapus'} • ${h['lesson'] == id ? 'Sesi ini' : 'Sesi lain'}'),
                  subtitle: Text('${h['at']}')),
            ]),
          ])),
    ];
    final status = 'Presensi: ${presence ?? 'belum tercatat'}';
    if (role == 'siswa') return Column(children: [Text(status), ...children]);
    return Card.outlined(key: ValueKey(s['student']), child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      title: Text(name), subtitle: Text(status), children: children));
  }

  // Presence is recorded per day, not per position. Never count a missing mark as absent.
  Iterable<Widget> attendanceByGrade(List<Json> students) sync* {
    for (final grade in grades) {
      final roster = students.where((s) => s['grade'] == grade).toList();
      if (roster.isEmpty) continue;
      const statuses = {'hadir', 'terlambat', 'izin', 'sakit', 'alpha'};
      if (roster.any((s) => !s.containsKey('presence') ||
          s['presence'] != null && !statuses.contains(s['presence']))) {
        continue;
      }
      final recorded = roster.where((s) => s['presence'] != null).length;
      final label = 'Presensi tercatat • ${_grade(grade)}';
      yield Card.filled(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label • $recorded/${roster.length}', style: Theme.of(context).textTheme.titleSmall),
          _kbmProgress(label, recorded, roster.length),
        ])));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final students = _items(report?['students']);
    final m = report?['metrics'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Lesson(widget.lesson, room: this),
      if (busy) const LinearProgressIndicator(),
      if (error != null) _Warning(error!),
      if (report != null) ...[
        PkgSectionTitle(switch (role) {
          'teacher' => 'Tindak lanjut binaan', 'guru' => 'Presensi & nilai',
          'admin' => 'Rekap sesi', _ => 'Progres saya',
        }),
        if (role == 'guru' && !busy) Text(writable
            ? 'Pencatatan sesi aktif.' : 'Hanya baca • pencatatan sesi tidak tersedia.'),
        if (staff) ...attendanceByGrade(students),
        if (role == 'admin' && m is Map) Text(
          'Dinilai ${m['assessed']}/${m['possible']} • Cakupan ${m['coverage'] == null ? '—' : '${(m['coverage'] * 100).round()}%'}\n'
          'Rata-rata: ${(m['mastery_mean'] as num?)?.toStringAsFixed(2) ?? '—'} dari 5\n'
          'Menit-kelas paralel (bukan durasi sesi): rencana ${m['planned_grade_minutes']}, '
          'dilaporkan ${m['reported_grade_minutes']}, tersampaikan ${m['delivered_grade_minutes']}'),
        if (role == 'admin' && m is Map) _kbmProgress('Cakupan penilaian sesi', m['assessed'], m['possible']),
        if (students.isEmpty) const Text('Belum ada data siswa untuk sesi ini.'),
        for (final s in students) student(s),
      ],
    ]);
  }
}

// One explicit choice and confirmation per learner. Never seed from prior ratings.
class _Choice extends StatefulWidget {
  const _Choice({super.key, required this.title, required this.options, required this.submit});
  final String title;
  final List<String> options;
  final ValueChanged<String> submit;
  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  String? value;
  @override
  Widget build(BuildContext context) => Column(children: [
    Wrap(spacing: 6, children: [for (final option in widget.options)
      ChoiceChip(label: Text(option), selected: value == option,
        onSelected: (selected) => setState(() => value = selected ? option : null))]),
    if (value != null) ...[
      Text('${widget.title}: $value'),
      FilledButton(onPressed: () => widget.submit(value!), child: const Text('Verifikasi & simpan')),
    ],
  ]);
}

class _Delivery extends StatefulWidget {
  const _Delivery({super.key, required this.data, required this.submit});
  final Json data;
  final void Function(int, String, String) submit;
  @override
  State<_Delivery> createState() => _DeliveryState();
}

class _DeliveryState extends State<_Delivery> {
  late int? percent = widget.data['percent'];
  late String notes = widget.data['notes'] ?? '';
  late String handover = widget.data['handover'] ?? '';
  @override
  Widget build(BuildContext context) => Column(children: [
    TextFormField(initialValue: percent?.toString(), keyboardType: TextInputType.number,
      decoration: const InputDecoration(label: Text('Tersampaikan (0–100%)', maxLines: 3),
        floatingLabelBehavior: FloatingLabelBehavior.always),
      onChanged: (v) => setState(() => percent = int.tryParse(v))),
    TextFormField(initialValue: notes, maxLength: 2000, maxLines: 3,
      decoration: const InputDecoration(labelText: 'Catatan'), onChanged: (v) => notes = v),
    TextFormField(initialValue: handover, maxLength: 2000, maxLines: 3,
      decoration: const InputDecoration(label: Text('Pesan untuk guru berikutnya', maxLines: 3),
        floatingLabelBehavior: FloatingLabelBehavior.always), onChanged: (v) => handover = v),
    FilledButton(onPressed: percent == null || percent! < 0 || percent! > 100 ? null :
        () => widget.submit(percent!, notes, handover), child: const Text('Simpan laporan')),
  ]);
}
