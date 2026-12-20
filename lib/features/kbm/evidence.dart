part of 'kbm_screen.dart';

List<Widget> _evidence(Json rating, {ValueChanged<String?>? act}) {
  const kinds = {'remedial':'Remedial', 'hafalan_7':'Hafalan 7 hari',
    'hafalan_30':'Hafalan 30 hari', 'hafalan_90':'Hafalan 90 hari'};
  final tasks = _items(rating['tasks']);
  final rubric = rating['rubric'];
  return [
    if (rubric is Json) Text([for (final e in rubricLabels.entries)
      if (rubric[e.key] is int) '${e.value} ${rubric[e.key]}'].join(' • ')),
    for (final t in tasks) if (kinds.containsKey(t['kind'])) ...[
      Text('Tugas: ${kinds[t['kind']]} • ${t['due']} • ${t['done'] == true ? 'Selesai' : 'Belum selesai'}'),
      if (act != null && t['done'] == false && t['id'] is String)
        TextButton(onPressed:() => act(t['id']), child:Text('Tandai ${kinds[t['kind']]} selesai')),
    ],
    if (act != null && !tasks.any((t) => t['kind'] == 'remedial'))
      TextButton(onPressed:() => act(null), child:const Text('Tambah remedial • 7 hari dari sesi')),
  ];
}

class _Rubric extends StatefulWidget {
  const _Rubric({required this.title, required this.submit});
  final String title;
  final ValueChanged<Json> submit;
  @override
  State<_Rubric> createState() => _RubricState();
}

class _RubricState extends State<_Rubric> {
  final values = <String,int>{};
  @override
  Widget build(BuildContext context) => ExpansionTile(title:const Text('Nilai dengan rubrik (opsional)'), children:[
    for (final e in rubricLabels.entries) Row(children:[Expanded(child:Text(e.value)),
      DropdownButton<int>(value:values[e.key], hint:const Text('1–5'), items:[
        for (int i=1;i<=5;i++) DropdownMenuItem(value:i, child:Text('$i'))],
        onChanged:(v) => setState(() => values[e.key] = v!))]),
    if (values.length == 3) ...[
      Text('${widget.title} • Nilai ${rubricScore(values)}/5'),
      FilledButton(onPressed:() => widget.submit(values), child:const Text('Verifikasi & simpan rubrik')),
    ],
  ]);
}
