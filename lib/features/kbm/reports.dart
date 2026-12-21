part of 'kbm_screen.dart';

// A missing denominator is not zero progress. Keep the counts visible in text.
Widget _kbmProgress(String label, Object? count, Object? total) {
  if (count is! num || total is! num || !count.isFinite || !total.isFinite ||
      total <= 0 || count < 0 || count > total) {
    return const SizedBox.shrink();
  }
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: LinearProgressIndicator(
      value: count / total, minHeight: 6, borderRadius: BorderRadius.circular(6),
      semanticsLabel: label, semanticsValue: '${(100 * count / total).round()}%',
    ),
  );
}

class ParentKbmReport extends ConsumerWidget {
  const ParentKbmReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final owner = auth.session;
    if (!auth.isAuthenticated || owner == null || owner.isExpired) return const SizedBox.shrink();
    final api = KbmApi(ref.watch(dioProvider), ref.watch(sessionStoreProvider), owner);
    if (!api.parent) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan KBM anak'), leading: BackButton(onPressed: () {
        if (context.canPop()) { context.pop(); } else { context.go('/monitoring'); }
      })),
      body: SafeArea(child: _ReminderPanel(key: ObjectKey(owner), api: api,
        child: _Reports(api: api, month: _wib.year == 2027 ? _wib.month : 1))),
    );
  }
}

class _Reports extends StatefulWidget {
  const _Reports({super.key, required this.api, required this.month, this.focus});
  final Json? focus;
  final KbmApi api;
  final int month;
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  static const periods = {'day':'Hari', 'week':'Pekan', 'month':'Bulan', 'semester':'Semester', 'year':'Tahun'};
  Uint8List? pdf;
  String reason = '';

  Future<void> view(String learner, String version) async {
    if (busy) return;
    setState(() { busy = true; notice = null; });
    try {
      final bytes = await api.officialPdf(day, learner, version);
      if (mounted) pdf = bytes;
    } catch (_) {
      notice = 'PDF resmi tidak tersedia. Muat ulang laporan.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  late DateTime day = _wib.year == 2027 && _wib.month == widget.month
      ? DateTime(2027, widget.month, _wib.day) : DateTime(2027, widget.month);
  late final api = widget.api;
  String period = 'month';
  String? student, error;
  Json? data;
  bool busy = false, reviewed = false;
  String? notice;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    final focus = widget.focus;
    if (focus != null) {
      day = DateTime.parse(focus['date']);
      period = 'semester';
    }
    load(learner: focus?['student'], checkRoster: focus != null);
  }

  Future<void> load({String? learner, Future<void> Function()? change, bool checkRoster = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      generation++;
      reviewed = false;
      reason = '';
      notice = null;
      data = null;
      error = null;
      student = learner;
    });
    try {
      if (change != null) {
        try {
          await change();
        } catch (e) {
          notice = e is KbmError && e.status == 409 ? 'Rapor berubah atau terkunci. Periksa hasil dan susun ulang bila perlu.' :
              'Status belum pasti. Periksa rapor terbaru sebelum mengulang.';
        }
      }
      if (checkRoster) {
        final available = await api.reports(period, day);
        if (!_items(available['students']).any((s) => s['student'] == learner)) {
          student = null;
          throw const KbmError('Siswa tidak tersedia untuk semester ini.');
        }
      }
      if (mounted) data = await api.reports(period, day, student: learner);
    } catch (e) {
      error = kbmMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickDay() async {
    final selected = await showDatePicker(context: context, initialDate: day, firstDate: DateTime(2027),
        lastDate: DateTime(2027, 12, 31), helpText: 'Tanggal acuan WIB', cancelText: 'Batal', confirmText: 'Pilih');
    if (selected == null || !mounted) return;
    final sameTerm = (selected.month <= 6) == (day.month <= 6);
    day = selected;
    await load(learner: sameTerm || api.owner.kbmRole == 'admin' || !api.canViewContext ? student : null);
  }

  String number(Object? value) => value is num && value.isFinite
      ? value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',') : '—';

  String teaching(Json m) {
    final delivered = m['delivered_grade_minutes'];
    return 'Tersampaikan: ${delivered == null ? 'belum dilaporkan' : number(delivered)}\n'
        'Dilaporkan ${number(m['reported_grade_minutes'])} • Rencana ${number(m['planned_grade_minutes'])} menit-kelas';
  }

  String scores(Json m) {
    final mean = m['mastery_mean'];
    final ratio = m['coverage'];
    final coverage = ratio is num && ratio >= 0 && ratio <= 1 ? ratio : null;
    return 'Penguasaan: ${mean == null ? 'belum dinilai' : '${number(mean)}/5'}\n'
        'Cakupan: ${coverage == null ? '—' : '${number(coverage * 100)}%'} (${number(m['assessed'])}/${number(m['possible'])})';
  }

  String suggestions(Json m) => 'Remedial ${m['remedial']} • Giliran ${m['rotation']} • '
      'Deres hafalan jatuh tempo ${m['murojaah']} • Terlambat ${m['overdue']}';

  Widget assessment(Json m, String scope) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(scores(m), style: Theme.of(context).textTheme.titleSmall),
      _kbmProgress('Cakupan penilaian • $scope', m['assessed'], m['possible']),
    ],
  );

  Widget competency(Json d) => Card.outlined(child: Padding(
    padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children:[
      Text('${displayText(d['title'])} • ${_positions[d['pos']] ?? 'Kompetensi'}',
        style: Theme.of(context).textTheme.titleSmall),
      if (d['first'] != null && d['last'] != null) Text('${d['first']} – ${d['last']}'),
      Text(
          '${d['rating'] == null ? 'Belum dinilai' : 'Nilai ${d['rating']}/5'}'
          '${d['rated'] == null ? '' : ' • ${d['rating'] == null ? 'dihapus ' : ''}${d['rated']}'}\n'
          'Saran: ${followUpLabels[d['action']] ?? 'Tindak lanjut'} • ${d['due'] ?? '—'}${d['overdue'] == true ? ' • Terlambat' : ''}'),
      if (operationsEnabled) ...[
        if (_academicText(d,guide:d['rubric'] == null).isNotEmpty)
          Text(_academicText(d,guide:d['rubric'] == null).trim()),
        ..._evidence(d),
      ],
    ])));

  List<Widget> semester(Json result, Json learner) {
    final card = result['rapor'];
    final pending = card?['correction'];
    final admin = widget.api.owner.kbmRole == 'admin';
    final verified = card?['status'] == 'verified';
    final key = learner['student'];
    void save({String? id}) => load(learner:key, change:() => widget.api.rapor(day, key, draftId:id, reviewed:id != null));
    Widget review(Json version) {
      final snapshot = version['summary'];
      final verified = version['status'] == 'verified';
      return Card.filled(child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title:Text(verified ? 'Rapor terverifikasi' : 'Tinjau draf rapor'),
        subtitle:Text(verified ? 'Salinan tetap • bisa berbeda dari hasil terkini' : 'Belum terlihat oleh siswa dan orang tua'),
        children:[
          if (version['version'] != null) Text('Versi ${version['version']}'),
          if (verified && version['version'] != null)
            OutlinedButton(onPressed: busy ? null : () => view(key, version['id']), child: const Text('Buka PDF resmi')),
          Text('${snapshot['student']['name']} • ${_grade(snapshot['student']['grade'])}\n${snapshot['from']} – ${snapshot['to']}'),
          assessment(snapshot['student'], 'Rapor semester'), Text(suggestions(snapshot['student'])),
          for (final d in _items(snapshot['details'])) competency(d),
          if (admin && !verified) ...[
            const _Warning('Permanen: setelah terbit, perubahan harus melalui versi koreksi baru.'),
            CheckboxListTile(value:reviewed, onChanged:(v) => setState(() => reviewed = v!),
              title:const Text('Saya sudah memeriksa siswa, semester, kelengkapan nilai dan tugas.')),
            FilledButton(onPressed:reviewed && !busy ? () => save(id:version['id']) : null,
              child:const Text('Verifikasi dan terbitkan')),
          ],
        ]));
    }
    return [
      if (card != null) review(card)
      else Text(result.containsKey('rapor') ? 'Belum ada rapor terverifikasi.' : 'Rapor semester belum tersedia.'),
      if (admin && !verified && result.containsKey('rapor') && _items(result['details']).isNotEmpty)
        OutlinedButton(onPressed:busy ? null : () => save(), child:Text(card == null ? 'Buat draf rapor' : 'Ganti draf dengan hasil terkini')),
      if (admin && verified && card['history'] is List) ...[
        ExpansionTile(title: const Text('Riwayat versi'), children: [
          for (final v in _items(card['history'])) ListTile(
            title: Text('Versi ${v['version']} • ${const {'verified':'Terbit','draft':'Draf','superseded':'Diganti'}[v['status']]}'),
            subtitle: Text(displayText(v['reason'] ?? 'Publikasi awal')),
            trailing: v['status'] == 'verified' ? IconButton(tooltip: 'PDF resmi versi ${v['version']}',
              onPressed: busy ? null : () => view(key, v['id']), icon: const Icon(Icons.picture_as_pdf)) : null,
          ),
        ]),
        if (pending != null) review(pending),
        TextField(maxLength: 500, enabled: !busy, autocorrect: false, enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Alasan koreksi'),
          onChanged: (v) => setState(() => reason = v.trim())),
        OutlinedButton(onPressed: busy || reason.isEmpty || reason.runes.length > 500 ? null : () {
          final explanation = reason;
          load(learner:key, change:() => api.correct(day, key, pending?['id'] ?? card['id'], explanation));
        }, child: Text(pending == null ? 'Buat draf koreksi' : 'Ganti draf koreksi')),
      ],
      const PkgSectionTitle('Hasil terkini • bukan rapor tetap'),
    ];
  }

  Widget verifiedContext(Json result, Json values) {
    String count(String key) => values[key]?.toString() ?? '—';
    final future = (result['as_of'] as String).compareTo(result['from']) < 0;
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Aktivitas terverifikasi', style: Theme.of(context).textTheme.titleMedium),
        Text(future ? 'Semester belum dimulai.' : '${result['from']} – ${result['as_of']} • WIB'),
        const Text('Status terkini • bukan nilai atau bagian rapor. — berarti data tidak tersedia.'),
        const SizedBox(height: 8),
        Text('Hari membaca Al-Qur’an: ${count('quran_days')}'),
        Text('Pasangan tugas PKG dan tanggal: ${count('task_days')}'),
        Text('Karakter aktif terkait: ${count('linked_characters')}'),
        Text('Poin bersih tugas: ${count('net_task_points')}'),
        const Text('Setiap tanggal baca dan setiap tugas per tanggal dihitung sekali. '
            'Karakter terkait saat pengiriman bukan tugas tambahan. '
            'Poin hanya dari transaksi tugas dalam rentang ini, bukan saldo.'),
      ])));
  }

  List<Widget> summary(Json result) {
    final m = result['metrics'] as Json;
    final roster = _items(result['students']);
    final details = _items(result['details'])..sort((a, b) => (a['due'] as String).compareTo(b['due']));
    final duties = _items(result['duties']);
    final groups = _items(result['groups']);
    final byGrade = _items(result['grades']).where((g) => grades.contains(g['grade']) &&
        roster.any((s) => s['grade'] == g['grade']));
    return [
      Text('${result['from']} – ${result['to']} • WIB'),
      if (roster.length == 1) PkgSectionTitle('${roster.single['name']} • ${_grade(roster.single['grade'])}'),
      if (operationsEnabled && student == null && roster.length == 1 &&
          (period == 'semester' || !api.parent && api.owner.kbmRole != 'siswa'))
        TextButton(onPressed: () => load(learner: roster.single['student']), child: const Text('Lihat langkah berikutnya')),
      if (operationsEnabled && student != null && _items(result['coaching']).isNotEmpty) ...[
        const PkgSectionTitle('Langkah berikutnya'),
        const Text('Saran periode ini • bukan tugas baru atau pengesahan.'),
        for (final step in _items(result['coaching'])) Card(child: ListTile(
          title: Text(step['title']), subtitle: Text([step['reason'], step['action'],
            if (step['due'] != null) 'Tenggat ${step['due']} WIB'].join('\n')))),
      ],
      if (groups.isEmpty && roster.isEmpty) const Text('Belum ada data untuk periode ini.'),
      if (api.canViewContext && period == 'semester' && roster.length == 1) ...[
        if (student == null && roster.single['student'] is String &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(roster.single['student']))
          OutlinedButton(onPressed: () => load(learner: roster.single['student']),
            child: const Text('Lihat aktivitas terverifikasi')),
        if (student != null && result['verified_context'] is Json)
          verifiedContext(result, result['verified_context'])
        else if (student != null) const Text('Aktivitas terverifikasi belum tersedia.'),
        ...semester(result, roster.single),
      ],
      Card.filled(child: Padding(padding: const EdgeInsets.all(12), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          assessment(m, 'Periode terpilih'),
          Text(teaching(m)),
          const Divider(),
          Text('Saran per ${result['as_of']} • bukan ketetapan', style: Theme.of(context).textTheme.titleSmall),
          Text(suggestions(m)),
        ]))),
      if (result['unmapped'] != 0) Text('${result['unmapped']} sesi tanpa durasi pos tidak dihitung.'),
      const ExpansionTile(title: Text('Cara membaca laporan'), children: [Padding(padding: EdgeInsets.all(12), child: Text(
        'Menit-kelas dijumlahkan per kelas, bukan waktu ruang. Rencana termasuk sesi mendatang. '
        'Tersampaikan dihitung dari persentase laporan guru, bukan nilai siswa.\n'
        'Cakupan = pasangan siswa dan kompetensi yang dinilai dari sesi selesai. Penguasaan = rata-rata nilai terakhir yang masih ada. '
        'Pilih Tahun untuk melihat akumulasi.\n'
        'Belum dinilai: giliran 7 hari. Nilai 1–2: remedial 7 hari. Nilai 3–5: Deres hafalan 14 hari. Terlambat termasuk dalam saran di atas.'))]),
      if (roster.length == 1) ...[
        const PkgSectionTitle('Kompetensi & tindak lanjut'),
        if (details.isEmpty) const Text('Belum ada kompetensi dari sesi selesai.'),
        for (final d in details) competency(d),
      ],
      if (groups.isNotEmpty || byGrade.isNotEmpty) ExpansionTile(title: const Text('Kelas, rombel & pos'), children: [
        for (final g in byGrade) Card.outlined(child: ListTile(title: Text(_grade(g['grade'])),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            assessment(g, _grade(g['grade'])), Text(teaching(g)),
          ]))),
        for (final g in groups) ListTile(title: Text('${_grade(g['group'])} • ${_grade(g['grade'])} • ${_positions[g['pos']]}'),
          subtitle: Text(teaching(g))),
      ]),
      if (duties.isNotEmpty && const {'admin','guru'}.contains(widget.api.owner.kbmRole))
        ExpansionTile(title: const Text('Penugasan • bukan presensi'), children: [
          for (final d in duties) Card.outlined(child: ListTile(
            title: Text('${d['name'] ?? 'Guru'} • Jadwal ${number(d['hours'])} jam'),
            subtitle: !operationsEnabled ? null : Text(d['actual_seconds'] is int
                ? 'Tugas selesai: ${number(d['actual_seconds']/3600)} jam • sesuai perhitungan server'
                : 'Durasi tugas selesai belum tersedia.'),
          )),
        ]),
      if (roster.length > 1) ...[
        const PkgSectionTitle('Pilih siswa'),
        for (final s in roster) ListTile(title: Text('${s['name']} • ${_grade(s['grade'])}'),
          subtitle: Text('${scores(s)}\n${suggestions(s)}'), trailing: const Icon(Icons.chevron_right),
          onTap: () => load(learner: s['student'])),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => pdf != null ? Column(children: [
    TextButton(onPressed: () => setState(() => pdf = null), child: const Text('Tutup PDF resmi')),
    Expanded(child: PdfViewer.data(pdf!, sourceName: 'rapor-${identityHashCode(pdf)}',
      params: PdfViewerParams(errorBannerBuilder: (_, _, _, _) => const Text('PDF tidak dapat dibuka.')))),
  ]) : LayoutBuilder(builder: (_, size) => ListView(
    key: ValueKey(generation), padding: pkgPagePadding(size.maxWidth, maxWidth: 760), children: [
      Wrap(spacing: 6, children: [for (final p in periods.entries) ChoiceChip(label: Text(p.value),
        selected: period == p.key, onSelected: busy ? null : (_) {
          if (period == p.key) return;
          period = p.key;
          load(learner: api.parent || api.owner.kbmRole == 'siswa' ? null : student);
        })]),
      Row(children: [Expanded(child: TextButton.icon(onPressed: busy ? null : pickDay,
        icon: const Icon(Icons.calendar_month), label: Text('${_date(day.toIso8601String())} 2027'))),
        IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : () => load(learner: student), icon: const Icon(Icons.refresh)),
      ]),
      if (student != null) OutlinedButton(onPressed: busy ? null : () => load(), child: const Text('Kembali ke daftar siswa')),
      if (busy) const LinearProgressIndicator(),
      if (notice != null) _Warning(notice!),
      if (error != null) _Warning(error!),
      if (data != null) ...summary(data!),
    ],
  ));
}
