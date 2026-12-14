part of 'announcement_screen.dart';

const _types = {
  'all': 'Semua akun aktif', 'role': 'Peran', 'individual': 'Individu',
  'grade': 'Tingkat', 'pamong': 'Pamong', 'kelompok': 'Kelompok binaan',
};
const _roles = {'staff': 'Staf', 'siswa': 'Siswa', 'ortu': 'Orang tua'};
const _grades = {
  'smp_7': 'SMP 7', 'smp_8': 'SMP 8', 'smp_9': 'SMP 9',
  'sma_10': 'SMA 10', 'sma_11': 'SMA 11', 'sma_12': 'SMA 12', 'pranikah': 'Pranikah',
};

String _audienceLabel(Map value) => [
  _types[value['type']], _roles[value['role']], _grades[value['grade']],
  if (value['target_id'] != null) 'ID ${value['target_id']}',
].whereType<String>().join(' • ');

String _estimate(Map preview) {
  final roles = preview['roles'];
  return [
    'Perkiraan: ${preview['total']} akun',
    if (roles is Map) for (final entry in roles.entries) '${_roles[entry.key]}: ${entry.value}',
    'Penerima ditentukan saat terbit.',
  ].join('\n');
}

List<Widget> _statistics(Map stats) {
  const statuses = {
    'pending': 'Menunggu', 'sending': 'Mengirim', 'sent': 'Diterima FCM',
    'skipped': 'Dilewati', 'revoked': 'Dicabut', 'failed': 'Gagal',
  };
  return [
    const Divider(), Text('Dibaca ${stats['read']} dari ${stats['total']} akun'),
    for (final role in stats['roles']) Text('${_roles[role['account_role']]}: ${role['readers']}/${role['recipients']} • Kotak masuk dibaca ${role['inbox_read']}/${role['inbox']}'),
    const Divider(), const Text('Notifikasi per perangkat (diterima FCM belum tentu tampil)'),
    if ((stats['deliveries'] as List).isEmpty) const Text('Belum ada pengiriman.'),
    for (final row in stats['deliveries']) Text('${_roles[row['account_role']]} • ${statuses[row['status']]}: ${row['devices']}'),
  ];
}

class _Editor extends StatefulWidget {
  const _Editor({required this.repo, required this.item, required this.cancel, required this.saved});
  final AnnouncementRepository repo;
  final Map? item;
  final VoidCallback cancel;
  final ValueChanged<Map> saved;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  late final Map initial = widget.item?['audience'] ?? {};
  late String type = initial['type'] ?? 'role';
  late String role = initial['role'] ?? 'siswa';
  late String grade = initial['grade'] ?? 'smp_7';
  late String target = '${initial['target_id'] ?? ''}';
  late bool important = widget.item?['priority'] == 'important';
  late String title = widget.item?['title'] ?? '';
  late String body = widget.item?['body'] ?? '';
  late String link = widget.item?['link'] ?? '';
  final files = <String, MultipartFile>{};
  bool busy = false;
  String? message;
  Map? estimate;
  bool get needsId => const {'individual', 'pamong', 'kelompok'}.contains(type);
  bool get group => const {'grade', 'pamong', 'kelompok'}.contains(type);
  Map<String, dynamic> get audience => {
    'type': type, if (type != 'all') 'role': role,
    if (type == 'grade') 'grade': grade,
    if (needsId) 'target_id': int.parse(target),
  };
  bool get validId => !needsId || (int.tryParse(target) ?? 0) > 0;

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() { busy = true; message = null; });
    try {
      await task();
    } catch (e) {
      message = _error(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick(String kind) => run(() async {
    try {
      MultipartFile? file;
      if (kind == 'pdf') {
        file = await pickAdminPdf();
      } else {
        const extensions = ['jpg', 'jpeg', 'png', 'webp'];
        final image = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
        if (image == null) return;
        final ext = image.extension?.toLowerCase();
        final length = await image.length() ?? 0;
        if (!extensions.contains(ext) || length > 4096 * 1024) throw const FormatException();
        file = MultipartFile.fromBytes(await readAdminPdf(image.readAsByteStream(), length),
          filename: image.name, contentType: DioMediaType.parse('image/${ext == 'jpg' ? 'jpeg' : ext}'));
      }
      if (file != null) files[kind] = file;
    } catch (_) {
      throw AnnouncementFailure(kind == 'pdf' ? 'Pilih PDF maksimal 10 MiB.' : 'Pilih JPEG, PNG, atau WebP maksimal 4 MiB.');
    }
  });

  Widget select(String label, String value, Map<String, String> values, ValueChanged<String> change) =>
    DropdownButtonFormField<String>(
      key: ValueKey((label, value)), initialValue: value, isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [for (final e in values.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
      onChanged: (next) => setState(() { estimate = null; change(next!); }),
    );

  Future<void> save() => run(() async {
    if (!form.currentState!.validate() || !validId) return;
    final result = await widget.repo.save(widget.item?['id'], {
      'title': title.trim(), 'body': body.trim(), 'priority': important ? 'important' : 'normal',
      if (link.trim().isNotEmpty) 'link': link.trim(), 'audience': audience,
    }, files);
    if (mounted) widget.saved(result);
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) { if (!popped && !busy) widget.cancel(); },
    child: Scaffold(
      appBar: AppBar(leading: BackButton(onPressed: () { if (!busy) widget.cancel(); }),
        title: Text(widget.item == null ? 'Buat draf' : 'Edit draf')),
      body: AbsorbPointer(absorbing: busy, child: SingleChildScrollView(
        padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 720), child: Form(key: form, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(initialValue: title, decoration: const InputDecoration(labelText: 'Judul'), maxLength: 120,
              validator: (v) => v!.trim().isEmpty ? 'Judul wajib diisi.' : null, onChanged: (v) => title = v),
            TextFormField(initialValue: body, decoration: const InputDecoration(labelText: 'Isi pengumuman'),
              minLines: 4, maxLines: 10, maxLength: 10000,
              validator: (v) => v!.trim().isEmpty ? 'Isi wajib diisi.' : null, onChanged: (v) => body = v),
            TextFormField(initialValue: link, decoration: const InputDecoration(labelText: 'Tautan HTTPS (opsional)'),
              maxLength: 2048, keyboardType: TextInputType.url, onChanged: (v) => link = v,
              validator: (v) => v!.trim().isNotEmpty && announcementLink(v.trim()) == null ? 'Gunakan HTTPS tanpa kredensial atau port.' : null),
            SwitchListTile(title: const Text('Penting'), value: important, onChanged: (v) => setState(() => important = v)),
            const PkgSectionTitle('Tujuan pengumuman', icon: Icons.groups_outlined),
            const SizedBox(height: 12),
            select('Penerima', type, _types, (v) {
              type = v; target = '';
              if (group && role == 'staff') role = 'siswa';
            }),
            if (type != 'all') select('Peran', role, group ? ({..._roles}..remove('staff')) : _roles, (v) {
              role = v; target = '';
            }),
            if (type == 'grade') select('Tingkat', grade, _grades, (v) => grade = v),
            if (needsId) TextFormField(key: ValueKey((type, role)), initialValue: target,
              decoration: InputDecoration(labelText: 'ID ${type == 'individual' ? (role == 'staff' ? 'pengguna' : 'siswa') : _types[type]}'),
              keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (_) => validId ? null : 'Masukkan ID positif.',
              onChanged: (v) => setState(() { target = v; estimate = null; })),
            OutlinedButton(onPressed: validId ? () => run(() async { estimate = await widget.repo.preview(audience); }) : null,
              child: const Text('Pratinjau penerima')),
            if (estimate != null) Text(_estimate(estimate!)),
            const SizedBox(height: 20),
            const PkgSectionTitle('Lampiran opsional', icon: Icons.attach_file),
            for (final kind in ['image', 'pdf']) ListTile(
              onTap: () => pick(kind), leading: const Icon(Icons.attach_file),
              title: Text(kind == 'image' ? 'Gambar (maks. 4 MiB)' : 'PDF (maks. 10 MiB)'),
              subtitle: Text(files[kind]?.filename ?? (widget.item?['has_$kind'] == true ? 'Tersimpan • ketuk untuk mengganti' : 'Pilih berkas')),
              trailing: files.containsKey(kind) ? IconButton(tooltip: 'Batalkan pilihan', onPressed: () => setState(() => files.remove(kind)), icon: const Icon(Icons.close)) : null,
            ),
            if (message != null) Text(message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (busy) const LinearProgressIndicator(),
            FilledButton(onPressed: busy ? null : save, child: const Text('Simpan draf')),
          ],
        )),
      )),
    ),
  );
}

class _Publish extends StatefulWidget {
  const _Publish({super.key, required this.repo, required this.item, required this.run, required this.busy, required this.published});
  final AnnouncementRepository repo;
  final Map item;
  final bool busy;
  final Future<void> Function(Future<void> Function()) run;
  final Future<void> Function(Map) published;

  @override
  State<_Publish> createState() => _PublishState();
}

class _PublishState extends State<_Publish> {
  // UTC fields represent wall-clock WIB, independent of the device time zone.
  DateTime get now => DateTime.now().toUtc().add(const Duration(hours: 7));
  DateTime? start, end;
  String? minute(DateTime? date) => date?.toIso8601String().substring(0, 16);

  Widget time(bool publish) {
    final value = publish ? start : end;
    void update(DateTime? v) => setState(() { if (publish) { start = v; } else { end = v; } });
    return ListTile(
      enabled: !widget.busy,
      title: Text(publish ? 'Waktu terbit (WIB)' : 'Berakhir (WIB)'),
      subtitle: Text(minute(value)?.replaceFirst('T', ' ') ?? (publish ? 'Sekarang' : 'Tanpa batas')),
      trailing: value == null ? const Icon(Icons.schedule) : IconButton(tooltip: 'Hapus waktu', onPressed: widget.busy ? null : () => update(null), icon: const Icon(Icons.clear)),
      onTap: () async {
        final initial = value ?? (publish ? null : start) ?? now;
        final day = await showDatePicker(context: context, firstDate: now, lastDate: DateTime(9999),
          initialDate: initial.isBefore(now) ? now : initial);
        if (day == null || !mounted) return;
        final clock = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
        if (clock != null && mounted) update(DateTime.utc(day.year, day.month, day.day, clock.hour, clock.minute));
      },
    );
  }

  bool get valid => (start == null || start!.isAfter(now)) && (end == null || end!.isAfter(start ?? now));

  Future<void> publish() => widget.run(() async {
    const invalid = AnnouncementFailure('Pilih waktu mendatang dan akhir setelah terbit (WIB).');
    if (!valid) throw invalid;
    final item = widget.item;
    final preview = await widget.repo.preview(item['audience']);
    if (!mounted) return;
    if (preview['total'] == 0) throw const AnnouncementFailure('Tidak ada penerima.');
    final ok = await _confirm(context, start == null ? 'Terbitkan' : 'Jadwalkan',
      '${item['title']}\n${_audienceLabel(item['audience'])}\n${_estimate(preview)}\n'
      'Terbit: ${minute(start) ?? 'sekarang'} WIB\nAkhir: ${minute(end) ?? 'tanpa batas'}\n'
      'Setelah dikonfirmasi, pengumuman tidak dapat diubah atau dibatalkan.');
    if (!mounted || !ok) return;
    if (!valid) throw invalid;
    final result = await widget.repo.publish(item['id'], start: minute(start), end: minute(end));
    if (mounted) await widget.published(result);
  });

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    time(true), time(false),
    FilledButton(onPressed: widget.busy ? null : publish, child: Text(start == null ? 'Terbitkan sekarang' : 'Jadwalkan')),
  ]);
}
