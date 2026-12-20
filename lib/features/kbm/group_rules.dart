part of 'kbm_screen.dart';

const _scopes = {'default':'Biasa', 'monday':'Senin', 'tuesday':'Selasa', 'friday':'Jumat'};
String _scopeLabel(String key) {
  final parts = key.split(':');
  return '${_scopes[parts.first] ?? parts.first} • ${parts.length == 1 ? 'Semua pos' : _positions[parts.last]}';
}

class _GroupRules extends StatefulWidget {
  const _GroupRules({super.key, required this.plan});
  final _PlanningState plan;
  @override
  State<_GroupRules> createState() => _GroupRulesState();
}

class _GroupRulesState extends State<_GroupRules> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  static const standard = '7+8+9,10+11+12';
  final partition = TextEditingController(text: standard);
  String scope = 'default', pos = '';
  String? error;
  _PlanningState get plan => widget.plan;
  String get rule => pos.isEmpty ? scope : '$scope:$pos';

  @override
  void dispose() {
    partition.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final date = await showDatePicker(context: context, firstDate: plan.first, lastDate: plan.last,
      selectableDayPredicate: (d) => const [1,2,5].contains(d.weekday) &&
          !plan.excluded.contains(d.toIso8601String().substring(0,10)), helpText: 'Tanggal rombel');
    if (mounted && date != null) setState(() => scope = date.toIso8601String().substring(0,10));
  }

  void save() {
    final text = partition.text.replaceAll(RegExp(r'\s+'), '');
    final parts = text.split(RegExp('[+,]'));
    if (parts.length != 6 || !parts.toSet().containsAll(['7','8','9','10','11','12'])) {
      setState(() => error = 'Gunakan kelas 7–12 masing-masing tepat sekali.');
      return;
    }
    if (plan.excluded.contains(scope)) {
      setState(() => error = 'Pilih tanggal selain hari libur.');
      return;
    }
    setState(() => error = null);
    plan.updateGroup(rule, text);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final busy = plan.busy;
    return ExpansionTile(title: Text('Rombel • ${plan.groups.isEmpty ? 'SMP dan SMA' : '${plan.groups.length} aturan'}'),
      subtitle: const Text('Atur per hari, tanggal atau pos'), children: [
        const Text('Urutan prioritas: tanggal, hari, biasa. Pada cakupan yang sama, aturan pos didahulukan. Perbedaan antarpos memecah sesi.'),
        Wrap(spacing: 6, children: [for (final e in plan.groups.entries) InputChip(label: Text('${_scopeLabel(e.key)}\n${e.value}'),
          onPressed: busy ? null : () => setState(() {
            scope = e.key.split(':').first;
            pos = e.key.contains(':') ? e.key.split(':').last : '';
            partition.text = e.value;
          }), onDeleted: busy ? null : () => plan.updateGroup(e.key, null))]),
        Wrap(spacing: 6, children: [for (final e in _scopes.entries) ChoiceChip(label: Text(e.value), selected: scope == e.key,
          onSelected: busy ? null : (_) => setState(() => scope = e.key)),
          ActionChip(label: Text(_scopes.containsKey(scope) ? 'Tanggal…' : scope), onPressed: busy ? null : pick)]),
        Wrap(spacing: 6, children: [for (final e in {'':'Semua pos', ..._positions}.entries)
          ChoiceChip(label: Text(e.value), selected: pos == e.key, onSelected: busy ? null : (_) => setState(() => pos = e.key))]),
        TextField(controller: partition, enabled: !busy, decoration: InputDecoration(labelText: 'Susunan kelas',
          helperText: '+ gabung, koma pisah. Contoh: 7+8,9,10+11,12', helperMaxLines: 2, errorText: error, errorMaxLines: 2)),
        Wrap(spacing: 6, children: [for (final e in const {'Pisah':'7,8,9,10,11,12','Dua jenjang':standard,'Gabung':'7+8+9+10+11+12'}.entries)
          ActionChip(label: Text(e.key), onPressed: busy ? null : () => partition.text = e.value)]),
        FilledButton.tonal(onPressed: busy ? null : save,
          child: Text('${plan.groups.containsKey(rule) ? 'Ganti' : 'Tambah'} aturan ${_scopeLabel(rule)}')),
        const Text('Hanya aturan yang sudah ditambahkan yang dipakai.'),
      ]);
  }
}
