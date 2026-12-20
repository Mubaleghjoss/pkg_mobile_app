part of 'kbm_screen.dart';

class _Attendance extends StatefulWidget {
  const _Attendance(this.api);
  final KbmApi api;
  @override
  State<_Attendance> createState() => _AttendanceState();
}

class _AttendanceState extends State<_Attendance> {
  int page = 1;
  bool busy = false, more = false;
  String? message;
  List<Json> records = [];
  late final AppLifecycleListener listener;

  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(onResume: () => load(page));
    load(1);
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  Future<void> load(int next, [Future<void> Function()? write]) async {
    if (busy) return;
    setState(() {
      busy = true;
      records = [];
      more = false;
      message = null;
      page = next;
    });
    try {
      if (write != null) {
        try {
          await write();
          message = 'Presensi diperbarui. Periksa status terbaru.';
        } catch (e) {
          if (e is KbmError && const {401,403,404}.contains(e.status)) rethrow;
          message = e is KbmError && const {409,422}.contains(e.status)
              ? 'Data berubah atau waktu tidak sesuai. Periksa kembali jadwal dan bentrok.'
              : 'Status belum pasti. Periksa presensi sebelum mengulang.';
        }
      }
      if (!mounted) return;
      final data = await widget.api.attendance(page: page);
      records = rows(data['records']);
      more = data['more'];
    } catch (e) {
      message = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    key: ObjectKey(records), padding: const EdgeInsets.all(16),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      const Text('Lintas tanggal • WIB • Menunggu keputusan, lalu tugas terbuka dan selesai.'),
      Wrap(children: [
        TextButton(onPressed: busy ? null : () => load(1), child: const Text('Perbarui presensi')),
        if (page > 1) TextButton(onPressed: busy ? null : () => load(page-1), child: const Text('Sebelumnya')),
      ]),
      Text('Halaman $page'),
      if (busy) const LinearProgressIndicator(),
      if (message != null) _Warning(message!),
      if (!busy && message == null && records.isEmpty) const Text('Tidak ada presensi.'),
      for (final row in records) _Punch(this, row, key: ObjectKey(row)),
      if (more) TextButton(onPressed: () => load(page+1), child: const Text('Berikutnya')),
    ],
  );
}

class _Punch extends StatefulWidget {
  const _Punch(this.panel, this.row, {super.key});
  final _AttendanceState panel;
  final Json row;
  @override
  State<_Punch> createState() => _PunchState();
}

class _PunchState extends State<_Punch> {
  late final r = widget.row;
  late String start = r['in'], end = r['out'] ?? '';
  String explanation = '';
  String? action;

  Widget field(String label, String value, ValueChanged<String> changed, {bool note = false}) =>
      TextFormField(initialValue: value, autocorrect: false, enableSuggestions: false,
        maxLength: note ? 500 : 19, maxLines: note ? 5 : 2, minLines: 1,
        decoration: InputDecoration(labelText: label),
        onChanged: (text) => setState(() => changed(text)));

  @override
  Widget build(BuildContext context) {
    final api = widget.panel.widget.api;
    final history = rows(r['history']);
    final pending = history.where((e) => e['status'] == 'pending').firstOrNull;
    final open = r['out'] == null;
    final checkout = action == 'Keluar sekarang';
    final correct = action == 'Ajukan koreksi';
    final valid = checkout || explanation.trim().isNotEmpty && explanation.trim().runes.length <= 500 &&
        (!correct || validCorrection(r, start, end));
    Widget choose(String label) => OutlinedButton(onPressed: () => setState(() => action = label), child: Text(label));
    return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${r['name'] ?? 'Guru'} • ${open ? 'Tugas terbuka' : 'Selesai'}', style: Theme.of(context).textTheme.titleMedium),
        Text('Efektif: ${r['in']} → ${r['out'] ?? 'belum keluar'}'),
        Text('Asli: ${r['original_in']} → ${r['original_out'] ?? 'belum keluar'}'),
        Text(r['start'] == null || r['end'] == null ? 'Jadwal tidak tersedia. Hubungi admin.' : 'Jadwal: ${r['start']} → ${r['end']}'),
        if (pending != null) const Text('Menunggu keputusan • waktu efektif belum berubah.'),
        for (final e in history) ...[
          const Divider(),
          Text('${const {'pending':'Diajukan','approved':'Disetujui','rejected':'Ditolak'}[e['status']]} • pengajuan ${e['requested_at']}'),
          Text('Sebelum: ${e['before_in']} → ${e['before_out'] ?? 'belum keluar'}\nUsulan: ${e['in']} → ${e['out']}\nAlasan: ${e['reason']}'),
          if (e['reviewed_at'] != null) Text('Ditinjau ${e['reviewed_at']} • ${e['note'] ?? ''}'),
        ],
        if (action == null && api.owner.isGuru && pending == null) ...[
          if (open && r['in'].startsWith(_today)) choose('Keluar sekarang'),
          if (r['start'] != null && r['end'] != null) choose('Ajukan koreksi'),
        ],
        if (action == null && api.owner.kbmRole == 'admin' && pending != null) ...[
          const Text('Jangan meninjau pengajuan sendiri.'), choose('Setujui'), choose('Tolak'),
        ],
        if (action != null) ...[
          if (checkout) const Text('Tutup tugas dengan waktu server?'),
          if (correct) ...[
            const Text('Ubah waktu dalam jadwal, tidak mendatang atau bertumpuk. Format WIB: YYYY-MM-DD HH:mm:ss'),
            field('Masuk', start, (v) => start = v), field('Keluar', end, (v) => end = v),
          ],
          if (!checkout) field(correct ? 'Alasan' : 'Catatan untuk guru', explanation, (v) => explanation = v, note: true),
          FilledButton(onPressed: !valid ? null : () => widget.panel.load(1, () => pending != null
              ? api.reviewAttendance(pending, approve: action == 'Setujui', note: explanation)
              : checkout ? api.submitAttendance(r) : api.submitAttendance(r, start:start, end:end, reason:explanation)),
              child: Text('Konfirmasi: $action')),
          TextButton(onPressed: () => setState(() { action = null; explanation = ''; }), child: const Text('Batal')),
        ],
      ],
    )));
  }
}
