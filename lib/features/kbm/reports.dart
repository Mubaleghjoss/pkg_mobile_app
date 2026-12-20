part of 'kbm_screen.dart';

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
      body: SafeArea(child: _Reports(key: ObjectKey(owner), api: api, month: _wib.year == 2027 ? _wib.month : 1)),
    );
  }
}

class _Reports extends StatefulWidget {
  const _Reports({super.key, required this.api, required this.month});
  final KbmApi api;
  final int month;
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  static const periods = {'day':'Hari', 'week':'Pekan', 'month':'Bulan', 'semester':'Semester', 'year':'Tahun'};
  static const actions = {'rotation':'Giliran penilaian', 'remedial':'Remedial', 'murojaah':'Murojaah'};
  late DateTime day = _wib.year == 2027 && _wib.month == widget.month
      ? DateTime(2027, widget.month, _wib.day) : DateTime(2027, widget.month);
  String period = 'month';
  String? student, error;
  Json? data;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({String? learner}) async {
    if (busy) return;
    setState(() {
      busy = true;
      data = null;
      error = null;
      student = learner;
    });
    try {
      data = await widget.api.reports(period, day, student: learner);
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
    day = selected;
    await load(learner: student);
  }

  String number(num value) => value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',');

  String teaching(Json m) {
    final delivered = m['delivered_grade_minutes'];
    return 'Tersampaikan: ${delivered == null ? 'belum dilaporkan' : number(delivered)}\n'
        'Dilaporkan ${number(m['reported_grade_minutes'])} • Rencana ${number(m['planned_grade_minutes'])} menit-kelas';
  }

  String scores(Json m) {
    final mean = m['mastery_mean'];
    final coverage = m['coverage'];
    return 'Penguasaan: ${mean == null ? 'belum dinilai' : '${number(mean)}/5'}\n'
        'Cakupan: ${coverage == null ? '—' : '${number(coverage * 100)}%'} (${m['assessed']}/${m['possible']})';
  }

  String suggestions(Json m) => 'Remedial ${m['remedial']} • Giliran ${m['rotation']} • '
      'Murojaah jatuh tempo ${m['murojaah']} • Terlambat ${m['overdue']}';

  List<Widget> summary(Json result) {
    final m = result['metrics'] as Json;
    final roster = _items(result['students']);
    final details = _items(result['details'])..sort((a, b) => (a['due'] as String).compareTo(b['due']));
    final duties = _items(result['duties']);
    final groups = _items(result['groups']);
    return [
      Text('${result['from']} – ${result['to']} • WIB'),
      if (roster.length == 1) PkgSectionTitle('${roster.single['name']} • ${_grade(roster.single['grade'])}'),
      if (groups.isEmpty && roster.isEmpty) const Text('Belum ada data untuk periode ini.'),
      Card(child: ListTile(title: Text(teaching(m)), subtitle: Text(scores(m)))),
      Text('Saran per ${result['as_of']} • bukan ketetapan'),
      Text(suggestions(m)),
      if (result['unmapped'] != 0) Text('${result['unmapped']} sesi tanpa durasi pos tidak dihitung.'),
      const ExpansionTile(title: Text('Cara membaca laporan'), children: [Padding(padding: EdgeInsets.all(12), child: Text(
        'Menit-kelas dijumlahkan per kelas, bukan waktu ruang. Rencana termasuk sesi mendatang. '
        'Tersampaikan dihitung dari persentase laporan guru, bukan nilai siswa.\n'
        'Cakupan = pasangan siswa dan kompetensi yang dinilai dari sesi selesai. Penguasaan = rata-rata nilai terakhir yang masih ada. '
        'Pilih Tahun untuk melihat akumulasi.\n'
        'Belum dinilai: giliran 7 hari. Nilai 1–2: remedial 7 hari. Nilai 3–5: murojaah 14 hari. Terlambat termasuk dalam saran di atas.'))]),
      if (roster.length == 1) ...[
        const PkgSectionTitle('Kompetensi & tindak lanjut'),
        if (details.isEmpty) const Text('Belum ada kompetensi dari sesi selesai.'),
        for (final d in details) Card(child: ListTile(
          title: Text('${d['title']} • ${_positions[d['pos']]}'),
          subtitle: Text('${d['first']} – ${d['last']}\n'
              '${d['rating'] == null ? 'Belum dinilai' : 'Nilai ${d['rating']}/5'}'
              '${d['rated'] == null ? '' : ' • ${d['rating'] == null ? 'dihapus ' : ''}${d['rated']}'}\n'
              '${actions[d['action']]} • ${d['due']}${d['overdue'] == true ? ' • Terlambat' : ''}'))),
      ],
      if (groups.isNotEmpty) ExpansionTile(title: const Text('Kelas, rombel & pos'), children: [
        for (final g in _items(result['grades'])) ListTile(title: Text(_grade(g['grade'])),
          subtitle: Text('${teaching(g)}\n${scores(g)}')),
        for (final g in groups) ListTile(title: Text('${_grade(g['group'])} • ${_grade(g['grade'])} • ${_positions[g['pos']]}'),
          subtitle: Text(teaching(g))),
      ]),
      if (duties.isNotEmpty && const {'admin','guru'}.contains(widget.api.owner.kbmRole))
        ExpansionTile(title: const Text('Penugasan • bukan presensi'), children: [
          for (final d in duties) ListTile(title: Text('${d['name'] ?? 'Guru'} • ${number(d['hours'])} jam')),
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
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, size) => ListView(
    key: ValueKey(student), padding: pkgPagePadding(size.maxWidth, maxWidth: 760), children: [
      Wrap(spacing: 6, children: [for (final p in periods.entries) ChoiceChip(label: Text(p.value),
        selected: period == p.key, onSelected: busy ? null : (_) {
          if (period == p.key) return;
          period = p.key;
          load(learner: student);
        })]),
      Row(children: [Expanded(child: TextButton.icon(onPressed: busy ? null : pickDay,
        icon: const Icon(Icons.calendar_month), label: Text('${_date(day.toIso8601String())} 2027'))),
        IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : () => load(learner: student), icon: const Icon(Icons.refresh)),
      ]),
      if (student != null) OutlinedButton(onPressed: busy ? null : () => load(), child: const Text('Kembali ke daftar siswa')),
      if (busy) const LinearProgressIndicator(),
      if (error != null) _Warning(error!),
      if (data != null) ...summary(data!),
    ],
  ));
}
