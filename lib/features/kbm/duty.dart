part of 'kbm_screen.dart';

class _Duty extends StatefulWidget {
  const _Duty({super.key, required this.api, required this.lesson, required this.refresh});
  final KbmApi api;
  final Json lesson;
  final VoidCallback refresh;
  @override
  State<_Duty> createState() => _DutyState();
}

class _DutyState extends State<_Duty> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  String get id => widget.lesson['id'];
  Json? data, other;
  List<Json> sessions = [];
  String? message, teacher;
  String reason = '';
  bool busy = false, swap = false, checked = false;
  late int month = DateTime.parse(widget.lesson['date']).month;
  List<Json> get choices => _items(data?['choices']);
  String? name(dynamic key) => choices.where((c) => c['teacher'] == key).firstOrNull?['name'];

  @override
  void initState() {
    super.initState();
    run(() async { data = await widget.api.duty(id); });
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() { busy = true; message = null; checked = false; });
    try {
      await work();
    } catch (e) {
      message = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void punch(bool finish) => run(() async {
    data = null;
    try {
      await widget.api.punch(id, finish: finish);
    } catch (_) {
      message = 'Periksa waktu sesi, tugas terbuka dan catatan terbaru sebelum mengulang.';
    }
    if (mounted) data = await widget.api.duty(id);
  });

  void loadMonth(int value) => run(() async {
    month = value;
    sessions = [];
    teacher = null;
    other = null;
    final list = await widget.api.sessions('2027-${_two(month)}');
    sessions = list.where((s) => s['id'] != id && _items(s['positions']).isNotEmpty &&
        (s['date'] as String).compareTo(_today) >= 0).toList();
  });

  void selectOther(Json row) => run(() async {
    teacher = null;
    other = null;
    final next = await widget.api.duty(row['id']);
    if (next['main'] == data?['main'] || name(next['main']) == null || _items(next['records']).isNotEmpty) {
      throw const KbmError('Pilih sesi lain dengan guru utama berbeda dan belum bertugas.');
    }
    other = row;
    teacher = next['main'];
  });

  void replace() => run(() async {
    final main = data!['main'];
    data = null;
    try {
      await widget.api.replaceMain(id, main, teacher!, reason, swapWith: other?['id']);
      message = 'Jadwal berubah. Hubungi guru untuk konfirmasi ulang.';
    } catch (_) {
      message = 'Periksa jadwal terbaru, bentrok dan ketersediaan guru sebelum mengulang.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message!)));
    widget.refresh();
  });

  Widget emergency() => ExpansionTile(maintainState:true, tilePadding: EdgeInsets.zero,
      title: const Text('Ganti guru darurat'), children: [
    const Text('Hanya sebelum sesi dan kegiatan dimulai. Server memeriksa bentrok dan batas mengajar.'),
    if (name(data!['main']) != null) SwitchListTile(title: const Text('Tukar dengan sesi lain'), value: swap, onChanged: busy ? null : (v) {
      setState(() { swap = v; teacher = null; other = null; checked = false; });
      if (v) loadMonth(month);
    }),
    if (swap) ...[
      DropdownButton<int>(isExpanded: true, value: month, items: [for (var i=1;i<=12;i++)
        DropdownMenuItem(value:i, child:Text(_months[i-1]))], onChanged:busy ? null : (v) => loadMonth(v!)),
      if (!busy && sessions.isEmpty) const Text('Tidak ada sesi lain bulan ini.'),
      DropdownButton<Json>(isExpanded:true, value:other, hint:const Text('Pilih sesi tujuan'), items:[
        for (final s in sessions) DropdownMenuItem(value:s, child:Text('${_summary(s)} • ${s['start_time']} • ${s['teacher'] ?? '—'}', overflow:TextOverflow.ellipsis))],
        onChanged:busy ? null : (s) => selectOther(s!)),
    ] else DropdownButton<String>(isExpanded:true, value:teacher, hint:const Text('Pilih guru pengganti'), items:[
      for (final c in choices) if (c['teacher'] != data!['main']) DropdownMenuItem<String>(value:c['teacher'], child:Text(c['name']))],
      onChanged:busy ? null : (v) => setState(() { teacher = v; checked = false; })),
    TextFormField(key:const ValueKey('reason'), initialValue:reason, enabled:!busy, maxLength:500, enableSuggestions:false, autocorrect:false,
      decoration:const InputDecoration(labelText:'Alasan singkat tanpa data pribadi'),
      onChanged:(v) => setState(() { reason = v.trim(); checked = false; })),
    if (teacher != null && reason.isNotEmpty) ...[
      Text('${_summary(widget.lesson)} • ${widget.lesson['start_time']} → ${name(teacher)}'),
      if (other != null) Text('${_summary(other!)} • ${other!['start_time']} → ${name(data!['main'])}'),
      CheckboxListTile(value:checked, onChanged:busy ? null : (v) => setState(() => checked = v!),
        title:const Text('Saya sudah memeriksa perubahan. Konfirmasi direset, guru perlu dihubungi manual.')),
      FilledButton(onPressed:checked && !busy ? replace : null, child:Text(swap ? 'Konfirmasi tukar' : 'Konfirmasi ganti')),
    ],
  ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final records = _items(data?['records']);
    final guru = widget.api.owner.isGuru;
    final theme = Theme.of(context);
    final main = guru ? null : name(data?['main']);
    final active = records.where((r) => r['out'] == null).length;
    return Card.filled(color: theme.colorScheme.surfaceContainer,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children:[
      Row(children: [
        Icon(Icons.badge_outlined, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(child: Semantics(header: true, child: Text(guru ? 'Tugas mengajar' : 'Penugasan guru',
            style: theme.textTheme.titleSmall))),
      ]),
      if (busy) const LinearProgressIndicator(),
      if (message != null) Semantics(liveRegion: true, child: Text(message!)),
      if (data == null && !busy) TextButton(onPressed:widget.refresh, child:const Text('Tugas belum tersedia • kembali ke jadwal')),
      if (data != null) ...[
        if (main != null) Text('Guru utama: $main'),
        if (!guru) Text(records.isEmpty ? 'Belum ada catatan masuk.' :
            '$active tugas terbuka • ${records.length - active} selesai'),
        for (final r in records) Padding(padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('${guru ? 'Tugas' : name(r['teacher']) ?? 'Guru'} • Masuk ${r['in']} WIB • Keluar ${r['out'] ?? '—'}')),
        if (guru && records.firstOrNull?['out'] == null) ...[
          Text(records.isEmpty ? 'Masuk saat sesi berlangsung • waktu server WIB' : 'Catat keluar sebelum berganti akun atau mengubah konfirmasi.'),
          FilledButton.tonalIcon(onPressed:busy ? null : () => punch(records.isNotEmpty),
            icon: Icon(records.isEmpty ? Icons.login : Icons.logout),
            label:Text(records.isEmpty ? 'Masuk tugas' : 'Keluar tugas')),
        ],
        if (!guru && records.isEmpty && data!['main'] != null &&
            DateTime.parse('${widget.lesson['date']}T${widget.lesson['start_time']}+07:00').isAfter(DateTime.now())) emergency(),
      ],
    ])));
  }
}
