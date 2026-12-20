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
  Json? confirm;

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
      confirm = null;
      feed = [];
    });
    try {
      if (action != null) {
        try {
          await api.handleReminder(action);
          notice = action['action'] == 'contact' ? 'Pendampingan tercatat.' : 'Tugas selesai.';
        } catch (_) {
          notice = 'Periksa daftar terbaru sebelum mengulang tindakan.';
        }
      }
      while (mounted) {
        queued = false;
        final current = await api.reminders();
        if (!queued) { feed = current; break; }
      }
    } catch (e) {
      error = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget entry(Json r) {
    final contact = r['action'] == 'contact';
    return ListTile(
      title: Text('${r['name']} • ${_grade(r['grade'])}\n${displayText(r['title'])}'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${followUpLabels[r['kind']] ?? 'Tindak lanjut'} • ${r['task'] == null ? 'Saran' : 'Tugas sesi ${r['date']}'}'),
        Text('${r['overdue'] ? 'Terlambat' : 'Hari ini'} • ${r['due']} WIB'),
        if (r['contacted']) const Text('Sudah didampingi Pamong • belum selesai'),
        if (r['action'] != null && confirm != r)
          TextButton(onPressed: () => setState(() => confirm = r),
            child: Text(contact ? 'Catat pendampingan Pamong' : 'Tandai selesai')),
        if (confirm == r) ...[
          Text(contact ? 'Sudah benar-benar mendampingi? Tidak mengirim pesan atau menyelesaikan tugas.' : 'Tugas ini sudah selesai?'),
          Wrap(children: [
            FilledButton(onPressed: () => refresh(r), child: const Text('Ya, simpan')),
            TextButton(onPressed: () => setState(() => confirm = null), child: const Text('Batal')),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (listener == null) return widget.child;
    final lateCount = feed.where((r) => r['overdue'] == true).length;
    final label = busy ? 'Memuat pengingat…' : error != null ? 'Pengingat tidak tersedia' :
        'Pengingat • ${feed.length - lateCount} hari ini • $lateCount terlambat';
    return Column(children: [
      Row(children: [
        Expanded(child: TextButton.icon(onPressed: () => setState(() => expanded = !expanded),
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis))),
        IconButton(tooltip: 'Perbarui pengingat', onPressed: busy ? null : () => refresh(), icon: const Icon(Icons.sync)),
      ]),
      if (expanded) Flexible(child: ListView.builder(
        itemCount: feed.length + 1,
        itemBuilder: (_, i) => i == 0 ? Padding(padding: const EdgeInsets.all(12),
          child: Text(error ?? notice ?? 'Semua tanggal • di luar filter laporan dan jadwal')) : entry(feed[i-1]),
      )),
      Expanded(child: widget.child),
    ]);
  }
}
