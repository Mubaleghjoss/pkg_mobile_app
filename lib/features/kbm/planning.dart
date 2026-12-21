part of 'kbm_screen.dart';

class _Planning extends StatefulWidget {
  const _Planning({required this.api, required this.close});
  final KbmApi api;
  final VoidCallback close;
  @override
  State<_Planning> createState() => _PlanningState();
}

class _PlanningState extends State<_Planning> {
  int step = 0, semester = 2;
  String grade = grades.first;
  String capacity = '';
  final rooms = <Json>[];

  Future<void> addRoom() async {
    final room = await showDialog<Json>(context:context, builder:(_) => _AcademicForm(inventory:rooms));
    if (mounted && room != null && !busy) setState(() => rooms.add(room));
  }

  Future<void> reference(Json target) async {
    final current = draft;
    final value = await showDialog<Json>(context:context, builder:(_) => _AcademicForm(target:target));
    if (!mounted || busy || current != draft || value == null) return;
    revise({'reference':{'target':target['key'],'value':value.isEmpty ? null : value}});
  }
  bool get validCapacity => capacity.isEmpty || (int.tryParse(capacity) ?? 0) >= 1 && (int.tryParse(capacity) ?? 0) <= 1000;
  TimeOfDay? start;
  final excluded = <String>{};
  final groups = <String, String>{};
  void updateGroup(String scope, String? value) => setState(() {
    if (value == null) { groups.remove(scope); } else { groups[scope] = value; }
  });
  final minutes = <String, int>{for (final pos in _positions.keys) pos: 30};
  final overrides = <String, Map<String, int>>{};
  final mapping = <String, String>{};
  bool valid(Map<String, int> values) => values.values.fold<int>(0, (a,b) => a+b) == 90;
  bool get ready => valid(minutes) && overrides.values.every(valid);

  Widget duration(Map<String, int> values) => Column(children: [
    for (final pos in _positions.entries) Row(children: [
      Expanded(child: Text(pos.value)),
      DropdownButton<int>(value: values[pos.key],
        items: [for (var i = 1; i <= 88; i++) DropdownMenuItem(value: i, child: Text('$i menit'))],
        onChanged: busy ? null : (n) => setState(() => values[pos.key] = n!)),
    ]),
    if (!valid(values)) const _Warning('Jumlah harus 90 menit.'),
  ]);

  Future<void> addOverride() async {
    bool allowed(DateTime d) => const [1,2,5].contains(d.weekday) && !excluded.contains(d.toIso8601String().split('T').first);
    final date = await showDatePicker(context: context, firstDate: first, lastDate: last,
        selectableDayPredicate: allowed, helpText: 'Ubah durasi satu tanggal');
    if (!mounted || date == null) return;
    setState(() => overrides.putIfAbsent(date.toIso8601String().split('T').first, () => {...minutes}));
  }
  final selected = <String, List<String>>{};
  final uuid = TextEditingController();
  List<Json>? catalog;
  Json? draft;
  int? teacherGap;
  int savedPage = 1;
  ({List<Json> records, bool more})? saved;
  bool listFailed = false;

  void hideSaved() => setState(() => saved = null);
  void showGap(int? index) => setState(() => teacherGap = index);

  void loadSaved(int page) => run(() async {
    listFailed = false;
    try {
      saved = await widget.api.savedDrafts(page);
      savedPage = page;
    } catch (_) {
      saved = null;
      listFailed = true;
    }
  });

  // Blade forms can store validated minute values as numeric strings.
  Map<String, int> readMinutes(Map values) => {
    for (final pos in _positions.keys) pos: int.parse('${values[pos]}'),
  };
  String? error;
  bool busy = false, reviewed = false, attempted = false;
  String get time => start == null ? 'Pilih jam mulai' : '${_two(start!.hour)}:${_two(start!.minute)}';
  DateTime get first => DateTime(2027, semester == 2 ? 1 : 7);
  DateTime get last => DateTime(2027, semester == 2 ? 7 : 13, 0);

  @override
  void dispose() {
    uuid.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await task();
    } catch (e) {
      error = kbmMessage(e);
      if (mounted && step == 2) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error!)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickTime() async {
    final next = await showTimePicker(context: context, initialTime: start ?? const TimeOfDay(hour: 19, minute: 30),
      helpText: 'Jam mulai WIB • 18:00–22:29', builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
    if (next == null || !mounted) return;
    final minutes = next.hour * 60 + next.minute;
    setState(() {
      if (minutes < 1080 || minutes > 1349) {
        start = null;
        error = 'Pilih jam mulai 18:00–22:29 WIB.';
      } else {
        error = null;
        start = next;
      }
    });
  }

  Future<void> holiday() async {
    final date = await showDatePicker(context: context, firstDate: first, lastDate: last,
        selectableDayPredicate: (d) => !overrides.containsKey(d.toIso8601String().split('T').first) &&
            !groups.keys.any((k) => k.startsWith(d.toIso8601String().substring(0, 10))),
        helpText: 'Kecualikan tanggal libur');
    if (date != null && mounted) setState(() => excluded.add(date.toIso8601String().split('T').first));
  }

  void materials() => run(() async {
    catalog ??= await widget.api.catalog();
    step = 1;
  });

  void preview({bool reopen = false}) => run(() async {
    final result = reopen ? await widget.api.reopen(uuid.text.trim()) : await widget.api.generate({
      'semester': semester, 'start_time': time, 'excluded_dates': excluded.toList()..sort(),
      'minutes': minutes,
      if (operationsEnabled && capacity.isNotEmpty) 'capacity': int.parse(capacity),
      if (operationsEnabled && rooms.isNotEmpty) 'rooms': rooms.toList(),
      if (groups.isNotEmpty) 'groups': groups,
      'overrides': [for (final item in overrides.entries) {'date': item.key, 'minutes': item.value}],
      if (mapping.isNotEmpty) 'material_pos': {
        for (final entry in mapping.entries) if (selected.values.any((ids) => ids.contains(entry.key))) entry.key: entry.value,
      },
      if (selected.values.any((ids) => ids.isNotEmpty)) 'materials': {
        for (final entry in selected.entries) if (entry.value.isNotEmpty) entry.key: entry.value,
      },
    });
    if (!mounted) return;
    uuid.text = result['id'];
    if (reopen) {
      semester = result['semester'];
      capacity = result['capacity']?.toString() ?? '';
      rooms..clear()..addAll(_items(result['rooms']));
      final parts = (result['start_time'] as String).split(':');
      start = TimeOfDay(hour: int.parse(parts.first), minute: int.parse(parts[1]));
      excluded..clear()..addAll(List<String>.from(result['excluded_dates']));
      minutes.addAll(result['minutes'] is Map ? readMinutes(result['minutes']) : {for (final pos in _positions.keys) pos: 30});
      groups.clear();
      if (result['groups'] is Map) groups.addAll(Map<String,String>.from(result['groups']));
      overrides.clear();
      for (final item in _items(result['overrides'])) {
        overrides[item['date']] = readMinutes(item['minutes']);
      }
      mapping.clear();
      if (result['material_pos'] is Map) mapping.addAll(Map<String,String>.from(result['material_pos']));
      selected.clear();
      for (final g in grades) {
        final ids = result['materials'] is Map ? result['materials'][g] : null;
        if (ids is List) selected[g] = List<String>.from(ids);
      }
    }
    saved = null;
    listFailed = false;
    teacherGap = null;
    draft = result;
    reviewed = false;
    attempted = false;
    step = 2;
  });

  void revise([Json? patch]) => run(() async {
    reviewed = false;
    final next = await widget.api.generate({'from_draft': draft!['id'], ...?patch}, previous:draft);
    if (!mounted) return;
    if (next['id'] is! String || next['id'] == draft!['id'] || next['status'] != 'draft') {
      throw const KbmError('Versi baru belum tersedia. Periksa kembali draf.');
    }
    uuid.text = next['id'];
    teacherGap = null;
    draft = next;
  });

  Widget edits(Json lesson, List<String> dates) {
    final slot = lesson['slot'];
    final locks = draft!['room_locks'];
    final pins = draft!['pins'];
    final pinned = pins is Map && pins.containsKey(slot);
    final teachers = _items(draft!['teachers']);
    final targets = _items(lesson['targets']).where((t) => t['piece'] != null);
    return ExpansionTile(
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Text(pinned ? 'Guru dikunci • ubah penugasan & target' : 'Atur guru & target',
          style: Theme.of(context).textTheme.labelLarge), children: [
      const Text('Pilihan belum tentu tersedia. Setiap perubahan membuat UUID baru. Periksa bentrok dan beban mengajar.'),
      if (operationsEnabled && rooms.isNotEmpty) ...[
        if (locks is Map && locks.containsKey(slot)) TextButton(
          onPressed: busy ? null : () => revise({'room':{'slot':slot,'name':null}}),
          child:const Text('Lepas kunci ruang')),
        DropdownButton<String>(isExpanded:true, hint:const Text('Pilih & kunci ruang'),
          items:[for (final room in rooms) DropdownMenuItem<String>(value:room['name'],
            child:Text('${room['name']} • ${room['capacity']} siswa', overflow:TextOverflow.ellipsis))],
          onChanged:busy ? null : (name) => revise({'room':{'slot':slot,'name':name}})),
      ],
      if (pinned) TextButton(onPressed: busy ? null : () => revise({'pin': {'slot': slot, 'teacher': null}}),
        child: const Text('Lepas kunci guru')),
      DropdownButton<String>(isExpanded: true, hint: const Text('Pilih & kunci guru'),
        items: [for (final t in teachers) DropdownMenuItem<String>(value: t['key'],
          child: Text('${t['name'] ?? 'Guru'}${lesson['teacher_key'] == t['key'] ? ' • saat ini' : ''}'
              '${t['limit'] == null ? '' : ' • maks. ${t['limit']}/bulan'}', overflow: TextOverflow.ellipsis))],
        onChanged: busy ? null : (key) => revise({'pin': {'slot': slot, 'teacher': key}})),
      for (final t in targets) ListTile(title: Text('${_grade(t['grade'])} • ${_positions[t['pos']]} • ${_Timeline._unit(t)}'),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (t['locked_from'] != null) Text('Dikunci dari ${t['locked_from']}'),
          DropdownButton<String>(isExpanded: true, hint: const Text('Pindah / kunci porsi'),
            items: [if (t['locked_from'] != null) const DropdownMenuItem(value: '', child: Text('Lepas kunci')),
              for (final d in dates) DropdownMenuItem(value: d, child: Text('${_date(d)}${d == lesson['date'] ? ' • saat ini' : ''}'))],
            onChanged: busy ? null : (date) => revise({'move': {'piece': t['piece'], 'date': date == '' ? null : date}})),
        ])),
    ]);
  }

  void publish() => run(() async {
    if (attempted || !reviewed || !KbmApi.complete(draft!)) return;
    attempted = true;
    await widget.api.publish(draft!, confirmed: reviewed);
    draft!['status'] = 'published';
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) => ListView(
    key: ValueKey((step, draft?['id'], teacherGap)), padding: pkgPagePadding(size.maxWidth, maxWidth: 760),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      PkgStagger(index: 0, id: 'step-$step', child: _PlanHeader(step)),
      if (busy) const LinearProgressIndicator(),
      if (error != null) _Warning(error!),
      if (step == 0) ...period(),
      if (step == 1) ...selection(),
      if (step == 2) ...review(),
    ],
  ));

  List<Widget> period() => [
    const Text('Senin, Selasa, Jumat • 90 menit per malam'),
    const SizedBox(height: 8),
    Wrap(spacing: 8, children: [for (final sem in [2, 1]) ChoiceChip(
      label: Text(sem == 2 ? 'Sem 2 • Jan–Jun' : 'Sem 1 • Jul–Des'), selected: semester == sem,
      onSelected: busy || semester == sem ? null : (_) => setState(() {
        semester = sem; groups.clear(); excluded.clear(); overrides.clear(); mapping.clear(); selected.clear(); error = null;
      }))]),
    Text('Ganti semester menghapus aturan, tanggal khusus, libur dan materi.',
        style: Theme.of(context).textTheme.bodySmall),
    const SizedBox(height: 12),
    Card.filled(child: ListTile(leading: const Icon(Icons.schedule), title: Text(time),
      subtitle: const Text('18:00–22:29 WIB'), trailing: const Icon(Icons.chevron_right),
      onTap: busy ? null : pickTime)),
    const SizedBox(height: 12),
    const PkgSectionTitle('Pembagian waktu'),
    ExpansionTile(title: Text('Durasi pos • ${minutes.values.join(' / ')} menit'),
      subtitle: const Text('Al-Qur’an • Hadits • Lainnya'), children: [duration(minutes)]),
    for (final item in overrides.entries) ExpansionTile(key: ValueKey(item.key), initiallyExpanded: true,
      title: Text(_date(item.key)), children: [duration(item.value),
        TextButton(onPressed: busy ? null : () => setState(() => overrides.remove(item.key)), child: const Text('Gunakan durasi biasa'))]),
    TextButton(onPressed: busy || !ready ? null : addOverride, child: const Text('Atur durasi tanggal tertentu')),
    if (!ready) const _Warning('Periksa durasi tiap tanggal.'),
    const SizedBox(height: 12),
    const PkgSectionTitle('Pengaturan kelas'),
    if (operationsEnabled) ExpansionTile(title: Text('Kapasitas per rombel${capacity.isEmpty ? ' (opsional)' : ': $capacity'}'),
      children: [TextFormField(initialValue:capacity, enabled:!busy, keyboardType:TextInputType.number,
        decoration:InputDecoration(labelText:'Batas siswa • kosongkan jika tidak dibatasi', errorText:validCapacity ? null : 'Isi 1–1.000'),
        onChanged:(v) => setState(() => capacity = v.trim()))]),
    if (operationsEnabled) ExpansionTile(title:Text('Daftar ruang (opsional) • ${rooms.length}/60'),children:[
      const Text('Jumlah siswa mengikuti batas yang lebih kecil antara ruang dan rombel.'),
      for (final room in rooms) ListTile(title:Text('${room['name']} • ${room['capacity']} siswa'),
        trailing:IconButton(tooltip:'Hapus ruang',icon:const Icon(Icons.remove_circle_outline),
          onPressed:busy ? null : () => setState(() => rooms.remove(room)))),
      TextButton(onPressed:busy || rooms.length >= 60 ? null : addRoom,child:const Text('Tambah ruang')),
    ]),
    _GroupRules(key: ValueKey(semester), plan: this),
    const SizedBox(height: 12),
    const PkgSectionTitle('Tanggal libur'),
    Wrap(spacing: 6, children: [for (final day in excluded.toList()..sort()) InputChip(
      label: Text(_date(day)), onDeleted: busy ? null : () => setState(() => excluded.remove(day)))]),
    OutlinedButton.icon(onPressed: busy ? null : holiday, icon: const Icon(Icons.event_busy), label: const Text('Tambah libur')),
    const SizedBox(height: 16),
    if (start == null) const Text('Pilih jam mulai di atas untuk melanjutkan.', textAlign: TextAlign.center),
    FilledButton(onPressed: busy || start == null || !ready || !validCapacity ? null : materials, child: const Text('Pilih materi PPG')),
    const Divider(height: 32),
    const PkgSectionTitle('Lanjutkan draf'),
    const SizedBox(height: 8),
    TextField(controller: uuid, enabled: !busy, decoration: const InputDecoration(labelText: 'UUID draf tersimpan')),
    TextButton(onPressed: busy ? null : () => preview(reopen: true), child: const Text('Buka kembali draf')),
    if (widget.api.canListDrafts) _SavedDrafts(this),
  ];

  List<Widget> selection() {
    final ids = selected[grade] ?? const <String>[];
    final options = {for (final item in catalog!) item['id'] as String: item};
    return [
      const Text('Tambahan opsional setelah target terstruktur. Pilih sesuai urutan belajar, maksimal 100 per kelas.'),
      const SizedBox(height: 12),
      const PkgSectionTitle('Pilih kelas'),
      Wrap(spacing: 6, runSpacing: 4, children: [for (final g in grades) ChoiceChip(
        label: Text('${_grade(g)} • ${selected[g]?.length ?? 0}'), selected: grade == g,
        onSelected: busy ? null : (_) => setState(() => grade = g))]),
      const SizedBox(height: 12),
      PkgSectionTitle('Pilihan ${_grade(grade)} • ${ids.length}/100'),
      Text('Pos berlaku untuk materi yang sama di semua kelas. Referensi saja tidak dinilai.',
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      for (final (i, id) in ids.indexed) Card(child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(displayText('${i + 1}. ${options[id]?['title'] ?? 'Tidak aktif • hapus materi ini'}')),
        DropdownButton<String>(isExpanded: true, value: mapping[id] ?? '',
          items: [const DropdownMenuItem(value: '', child: Text('Referensi saja')),
            for (final p in _positions.entries) DropdownMenuItem(value: p.key, child: Text(p.value))],
          onChanged: busy ? null : (pos) => setState(() {
            if (pos == '') { mapping.remove(id); } else { mapping[id] = pos!; }
          })),
        Wrap(alignment: WrapAlignment.end, children: [
          IconButton(tooltip: 'Naikkan urutan', icon: const Icon(Icons.arrow_upward),
              onPressed: busy || i == 0 ? null : () => setState(() => ids.insert(i - 1, ids.removeAt(i)))),
          IconButton(tooltip: 'Hapus pilihan', icon: const Icon(Icons.remove_circle_outline),
              onPressed: busy ? null : () => setState(() => ids.removeAt(i))),
        ]),
      ]))),
      FilledButton(onPressed: busy ? null : () => preview(), child: const Text('Buat draf baru & tinjau')),
      TextButton(onPressed: busy ? null : () => setState(() { step = 0; error = null; }), child: const Text('Ubah periode')),
      const Divider(height: 24),
      const PkgSectionTitle('Katalog PPG'),
      if (options.isEmpty) const Text('Tidak ada tambahan materi aktif.'),
      for (final entry in options.entries) CheckboxListTile(value: ids.contains(entry.key),
        title: Text(displayText('${entry.value['title']}')), subtitle: entry.value['start_page'] == null ? null :
            Text('Halaman ${entry.value['start_page']}–${entry.value['end_page']}'),
        onChanged: busy || (ids.length >= 100 && !ids.contains(entry.key)) ? null : (add) => setState(() {
          if (add == true) { (selected[grade] ??= []).add(entry.key); } else { ids.remove(entry.key); }
        })),
    ];
  }

  List<Widget> overview(Json data, List<Json> sessions, int missing) {
    final published = data['status'] == 'published';
    return [
      _DraftSummary(uuid.text, [
        'Semester $semester', '$time WIB', '${sessions.length} sesi', '${excluded.length} libur',
      ]),
      if (!published && missing > 0)
        OutlinedButton(onPressed: busy ? null : () => showGap(0),
          child: Text('Tinjau $missing sesi tanpa guru')),
      if (excluded.isNotEmpty) Text(excluded.map(_date).join(', ')),
      if (operationsEnabled && data['coverage'] is Json)
        _Coverage(this, data['coverage'], sessions, editable: !published && !attempted, key: ValueKey(uuid.text)),
      if (published) ...[
        const PkgSectionTitle('Jadwal sudah diterbitkan'),
        FilledButton(onPressed: widget.close, child: const Text('Lihat jadwal')),
      ] else ...[
        if (!attempted) TextButton(onPressed: busy ? null : () => revise(), child: const Text('Hitung ulang dengan kunci')),
        if (groups.isNotEmpty) Text(groups.entries.map((e) => '${_scopeLabel(e.key)}: ${e.value}').join('\n')),
        if (!KbmApi.complete(data)) const _Warning('Draf belum lengkap. Perbaiki kekurangan dan buat draf baru.'),
        if ((data['gaps'] as List).isNotEmpty) _PlanGaps(data['gaps']),
        if (attempted && !busy) const _Warning('Periksa status melalui UUID. Untuk konflik, buat dan tinjau draf baru.'),
        TextButton(onPressed: busy ? null : () => setState(() { step = 0; error = null; }),
            child: const Text('Kembali ke pengaturan • tanpa kunci')),
      ],
      const Divider(height: 24),
      const PkgSectionTitle('Penugasan & target'),
    ];
  }

  List<Widget> review() {
    final data = draft!;
    final sessions = rows(data['sessions']);
    final published = data['status'] == 'published';
    final missing = sessions.where((s) => '${s['teacher'] ?? ''}'.trim().isEmpty).toList();
    final index = teacherGap;
    final visible = index == null ? sessions : [missing[index]];
    final locks = data['room_locks'];
    final seen = <String>{};
    final dates = {for (final s in sessions) if (s['editable'] == true) s['date'] as String}.toList()..sort();
    return [
      if (index == null) ...overview(data, sessions, missing.length)
      else _TeacherGapNav(this, missing.length, index),
      for (final lesson in visible) ...[
        if (index != null && (lesson['editable'] != true || lesson['slot'] == null || attempted))
          const Text('Sesi ini hanya dapat ditinjau.'),
        const SizedBox(height: 12),
        if (operationsEnabled && lesson['headcount'] is int)
          Text('Siswa aktif: ${lesson['headcount']}${data['capacity'] == null ? '' : '/${data['capacity']}'}'),
        if (operationsEnabled && rooms.isNotEmpty)
          Text(lesson['room'] == null ? 'Belum mendapat ruang' : locks is Map && locks.containsKey(lesson['slot'])
            ? 'Ruang dikunci' : lesson['editable'] == true ? 'Saran ruang otomatis' : 'Ruang terjadwal'),
        if (operationsEnabled && lesson['merge_with'] is String)
          Text('Saran: gabung dengan ${_grade(lesson['merge_with'])}. Ubah rombel dan buat draf baru; tidak otomatis.'),
        _Lesson(lesson, key: lesson['slot'] == null ? null : ValueKey(lesson['slot']),
        controls: !published && !attempted && lesson['editable'] == true && lesson['slot'] != null ? Builder(builder: (_) => edits(lesson, dates)) : null),
        if (operationsEnabled && !published && !attempted &&
            (index == null || lesson['editable'] == true && lesson['slot'] != null))
          for (final t in _items(lesson['targets'])) if (academicTarget(t) && seen.add(t['key']))
            TextButton(onPressed:busy ? null : () => reference(t),
              child:Text('Atur rujukan • ${_grade(t['grade'])} • ${displayText(t['title'])}')),
      ],
      if (KbmApi.complete(data) && !attempted) ...[
        CheckboxListTile(value: reviewed, onChanged: busy ? null : (v) => setState(() => reviewed = v!),
            title: const Text('Saya sudah memeriksa semua tanggal, libur, ketersediaan guru, dan target per kelas.')),
        const Text('Terbitkan sekaligus untuk satu semester. Jadwal tidak dapat ditimpa.'),
        FilledButton(onPressed: reviewed && !busy ? publish : null, child: Text('Konfirmasi terbitkan semester $semester')),
      ],
    ];
  }
}
