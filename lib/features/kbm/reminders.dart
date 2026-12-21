part of 'kbm_screen.dart';

class _ReminderPanel extends StatefulWidget {
  const _ReminderPanel({super.key, required this.api, required this.child, this.enabled = true});
  final KbmApi api;
  final Widget child;
  final bool enabled;
  @override
  State<_ReminderPanel> createState() => _ReminderPanelState();
}

class _ReminderPanelState extends State<_ReminderPanel> {
  late final api = widget.api;
  AppLifecycleListener? listener;
  List<Json> feed = [];
  bool expanded = false, busy = false, queued = false;
  String? error, notice;
  Json? confirm, focus;
  String window = 'due', state = 'all';
  String? student;
  static const windows = {'due':'Sampai hari ini','late':'Terlambat','today':'Hari ini','upcoming':'Besok – H+7','all':'Semua hingga H+7'};
  static const states = {'all':'Semua status','pending':'Belum didampingi','contacted':'Sudah didampingi'};

  Widget filters(Map<String,String> choices, String selected, ValueChanged<String> change) =>
      Wrap(spacing: 6, children: [for (final item in choices.entries)
        ChoiceChip(label: Text(item.value), selected: selected == item.key,
          onSelected: busy || selected == item.key ? null : (_) { change(item.key); refresh(); })]);

  @override
  void initState() {
    super.initState();
    if (!operationsEnabled || !widget.enabled) return;
    listener = AppLifecycleListener(onResume: refresh);
    api.onMutation = refresh;
    refresh();
  }

  @override
  void dispose() {
    listener?.dispose();
    api.onMutation = null;
    super.dispose();
  }

  Future<void> refresh([Json? action]) async {
    if (busy) {
      if (action == null) queued = true;
      return;
    }
    setState(() {
      busy = true;
      error = notice = null;
      confirm = focus = null;
      feed = [];
    });
    try {
      if (action != null) {
        try {
          await api.handleReminder(action);
          notice = action['action'] == 'contact' ? 'Pendampingan tercatat.' : 'Tugas selesai.';
        } on KbmError catch (e) {
          if (const {401,403,404}.contains(e.status)) rethrow;
          notice = 'Periksa daftar terbaru sebelum mengulang tindakan.';
        } catch (_) {
          notice = 'Periksa daftar terbaru sebelum mengulang tindakan.';
        }
      }
      while (mounted) {
        queued = false;
        final current = await api.reminders(window: window, state: state, student: student);
        if (!queued) { feed = current; break; }
      }
    } catch (e) {
      student = null;
      error = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget entry(Json r) {
    final contact = r['action'] == 'contact';
    return Card.outlined(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
      title: Text('${r['name']} • ${_grade(r['grade'])}\n${displayText(r['title'])}'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${followUpLabels[r['kind']] ?? 'Tindak lanjut'} • ${r['task'] == null ? 'Saran' : 'Tugas sesi ${r['date']}'}'),
        Text('${windows[r['timing']]} • ${r['due']} WIB'),
        if (r['scheduled'] == true) const Text('⏰ Terjadwal • dalam aplikasi'),
        if (r['contacted']) const Text('Sudah didampingi Pamong • belum selesai'),
        if (r['action'] != null && confirm != r)
          TextButton(onPressed: () => setState(() => confirm = r),
            child: Text(contact ? 'Catat pendampingan Pamong' : 'Tandai selesai')),
        if (confirm == null && r['task'] != null && DateTime.tryParse(r['date'])?.year == 2027)
          TextButton(onPressed: () => setState(() {
            expanded = false;
            focus = {'student':r['student'], 'date':r['date']};
          }), child: const Text('Buka rekap semester')),
        if (confirm == null && student == null && api.owner.kbmRole == 'teacher')
          TextButton(onPressed: () { student = r['student']; refresh(); }, child: const Text('Hanya siswa ini')),
        if (confirm == r) ...[
          Text(contact ? 'Sudah benar-benar mendampingi? Tidak mengirim pesan atau menyelesaikan tugas.' : 'Tugas ini sudah selesai?'),
          Wrap(children: [
            FilledButton(onPressed: () => refresh(r), child: const Text('Ya, simpan')),
            TextButton(onPressed: () => setState(() => confirm = null), child: const Text('Batal')),
          ]),
        ],
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (listener == null) return widget.child;
    const titles = {'late': 'Terlambat', 'today': 'Hari ini', 'upcoming': 'Mendatang'};
    final groups = <String, List<Json>>{
      for (final key in titles.keys)
        if (window == 'all' || window == key || window == 'due' && key != 'upcoming') key: [],
    };
    for (final row in feed) {
      groups[row['timing']]!.add(row);
    }
    final counts = groups.entries.map((g) => '${g.value.length} ${titles[g.key]!.toLowerCase()}');
    final filtered = state != 'all' || student != null;
    final label = busy ? 'Memuat pengingat…' : error != null ? 'Pengingat tidak tersedia' :
        '${filtered ? 'Pengingat terfilter' : 'Pengingat'} • ${counts.join(' • ')}';
    final tasks = feed.where((r) => r['task'] != null).length;
    final items = <Json>[for (final group in groups.values) ...group];
    final theme = Theme.of(context);
    return Column(children: [
      Material(color: theme.colorScheme.surfaceContainerLow, child: Row(children: [
        Expanded(child: Semantics(expanded: expanded, child: TextButton.icon(
          onPressed: () => setState(() => expanded = !expanded),
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)))),
        IconButton(tooltip: 'Perbarui pengingat', onPressed: busy ? null : () => refresh(), icon: const Icon(Icons.sync)),
      ])),
      if (expanded) Flexible(child: ListView.builder(
        itemCount: items.length + 1,
        itemBuilder: (_, i) => i == 0 ? Padding(padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (error != null || notice != null) Semantics(liveRegion: true, child: Text(error ?? notice!)),
            Text('Lintas sesi • di luar filter laporan dan jadwal', style: theme.textTheme.bodySmall),
            if (!busy && error == null) Text('${feed.length} pengingat • $tasks tugas • ${feed.length - tasks} saran',
                style: theme.textTheme.titleSmall),
            ExpansionTile(title: Text(api.owner.kbmRole == 'teacher' ? 'Prioritas Pamong' : 'Filter pengingat'),
              subtitle: Text('${windows[window]} • ${states[state]}'), children: [
                filters(windows, window, (v) => window = v),
                filters(states, state, (v) => state = v),
              ]),
            if (student != null) TextButton(onPressed: busy ? null : () { student = null; refresh(); }, child: const Text('Semua siswa')),
            if (!busy && feed.isEmpty && error == null) const Text('Tidak ada pengingat untuk pilihan ini.'),
          ])) : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (i == 1 || items[i-2]['timing'] != items[i-1]['timing'])
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Semantics(header: true, child: Text(
                  '${titles[items[i-1]['timing']]} • ${groups[items[i-1]['timing']]!.length}',
                  style: theme.textTheme.titleSmall?.copyWith(color: items[i-1]['timing'] == 'late'
                      ? theme.colorScheme.error : theme.colorScheme.primary)))),
            entry(items[i-1]),
          ]),
      )),
      if (focus != null) TextButton(onPressed: () => setState(() => focus = null), child: const Text('Tutup rekap pengingat')),
      Expanded(child: focus == null ? widget.child : _Reports(key: ObjectKey(focus), api: api, month: 1, focus: focus)),
    ]);
  }
}
