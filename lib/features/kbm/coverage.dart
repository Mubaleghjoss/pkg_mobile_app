part of 'kbm_screen.dart';

class _Coverage extends StatelessWidget {
  const _Coverage(this.plan, this.data, this.sessions, {required this.editable, super.key});
  final _PlanningState plan;
  final Json data;
  final List<Json> sessions;
  final bool editable;

  Widget target(String label, String key) {
    for (final lesson in sessions) {
      for (final t in _items(lesson['targets'])) {
        if (t['key'] != key) continue;
        return ExpansionTile(tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text('$label • ${_grade(t['grade'])} • ${displayText(t['title'])}'),
          children: [
            Text('${_summary(lesson)} • ${lesson['start_time']} WIB'),
            Text(lesson['teacher'] is String && (lesson['teacher'] as String).trim().isNotEmpty
                ? 'Guru dalam draf: ${lesson['teacher']}' : 'Guru belum ditentukan dalam draf.'),
            Text(_Timeline._unit(t)),
            const Text('Rujukan manual, belum diverifikasi. Periksa sumber asli.'),
            if (editable && academicTarget(t)) TextButton(
              onPressed: plan.busy ? null : () => plan.reference(t), child: const Text('Atur rujukan')),
          ]);
      }
    }
    return Text('$label tidak ditemukan dalam draf ini.');
  }

  Widget position(BuildContext context, String grade, Json p) {
    const warnings = {'missing_metadata':'Judul atau kategori kosong',
      'missing_reference':'Rujukan manual belum lengkap', 'duplicate':'Rentang sama',
      'overlap':'Rentang beririsan', 'gap':'Jeda antar-rujukan • mungkin disengaja'};
    final pos = _positions[p['pos']] ?? 'Pos';
    return Card.filled(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$pos • ${p['minutes'] ?? '—'} menit', style: Theme.of(context).textTheme.titleMedium),
        Text('${p['assigned_meetings'] ?? '—'} dari ${p['meetings'] ?? '—'} pertemuan berisi target • ${p['targets'] ?? '—'} target • ${p['parts'] ?? '—'} bagian'),
        _kbmProgress('Pertemuan dengan target PPG • ${_grade(grade)} • $pos', p['assigned_meetings'], p['meetings']),
        if (p['meetings'] == 0) const Text('Belum ada pertemuan.'),
        if (p['targets'] == 0) const Text('Tanpa target. Periksa kelas, semester, materi aktif dan pemetaan pos, kecuali untuk latihan.'),
        if (p['requires_sharing'] == true) const Text('Beberapa bagian perlu berbagi pertemuan. Tinjau beban.'),
        for (final issue in _items(p['issues'])) ...[
          const Divider(),
          Text('${warnings[issue['code']] ?? 'Periksa struktur'}${issue['from'] == null ? '' : ' ${issue['from']}–${issue['to']}'} • ${issue['title'] ?? ''}'),
          if (issue['target'] is String) target('Buka target', issue['target']),
          if (issue['related'] is String) target('Pembanding', issue['related']),
        ],
      ],
    )));
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(title: const Text('Cakupan kurikulum'),
    subtitle: Text('${data['meeting_days']} hari belajar • ${data['schedule_ready'] == true ? 'jadwal siap' : 'periksa kendala jadwal'}${data['needs_review'] == true ? ' • perlu ditinjau' : ''}'),
    children: [
      const Text('Pratinjau, bukan realisasi. Catatan cakupan tidak menghalangi penerbitan.'),
      for (final g in _items(data['grades'])) if (grades.contains(g['grade']))
        ExpansionTile(title: Text('Kelas ${_grade(g['grade'])}'),
          subtitle: const Text('Target PPG per pos'), children: [
          for (final p in _items(g['positions'])) position(context, g['grade'], p),
        ]),
    ]);
}
