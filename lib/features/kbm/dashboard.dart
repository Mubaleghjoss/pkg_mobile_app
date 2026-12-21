part of 'kbm_screen.dart';

class _ScheduleDashboard extends StatelessWidget {
  const _ScheduleDashboard({
    required this.scoped, required this.visible, required this.today,
    required this.month, required this.shared, required this.selected,
    required this.expanded, required this.toggle, required this.select,
  });

  final List<Json> scoped, visible;
  final String today;
  final int month;
  final bool shared, expanded;
  final String? selected;
  final VoidCallback toggle;
  final ValueChanged<String?> select;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final period = '2027-${_two(month)}';
    final includesToday = selected == null ? today.startsWith(period) : selected == today;
    final saved = visible.where((s) => s['journal'] is Json).length;
    final known = !shared && visible.isNotEmpty && visible.every((s) =>
        s['journal'] is Json || s.containsKey('journal') && s['journal'] == null);
    final pending = visible.where((s) => s['journal'] == null && s['can_submit'] == true).length;
    final summary = [
      '${visible.length} sesi',
      if (includesToday) '${visible.where((s) => s['date'] == today).length} hari ini',
      if (!shared && pending > 0) '$pending jurnal bisa diisi',
    ].join(' • ');
    return Card.filled(
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: colors.surfaceContainer,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(expanded: expanded, child: InkWell(
            onTap: toggle,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
              Icon(Icons.calendar_month_outlined, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(selected == null ? 'Kalender ${_months[month - 1]}' : _date(selected!),
                    style: theme.textTheme.titleSmall),
                Text(summary, style: theme.textTheme.bodyMedium),
              ])),
              Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ])),
          )),
          if (known) ...[
            Text('Jurnal tersimpan • $saved/${visible.length}', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: saved / visible.length,
                semanticsLabel: 'Progres jurnal', borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 8),
          ],
          if (selected != null) TextButton.icon(onPressed: () => select(null),
              icon: const Icon(Icons.clear), label: const Text('Semua tanggal')),
          if (expanded) _MonthDays(month: month, sessions: scoped, today: today,
              selected: selected, select: select),
        ]),
      ),
    );
  }
}

class _MonthDays extends StatelessWidget {
  const _MonthDays({required this.month, required this.sessions, required this.today,
    required this.selected, required this.select});
  final int month;
  final List<Json> sessions;
  final String today;
  final String? selected;
  final ValueChanged<String> select;
  static const weekdays = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final counts = <String, int>{};
    for (final row in sessions) {
      counts.update(row['date'], (n) => n + 1, ifAbsent: () => 1);
    }
    final first = DateTime.utc(2027, month).weekday - 1;
    final length = DateTime.utc(2027, month + 1, 0).day;
    return LayoutBuilder(builder: (context, constraints) {
      // Keep full touch targets. When seven won't fit, label each day directly.
      final scaled = MediaQuery.textScalerOf(context).scale(12) * 3.2;
      final minimum = scaled < 48 ? 48.0 : scaled;
      final columns = (constraints.maxWidth / minimum).floor().clamp(1, 7);
      final width = (constraints.maxWidth / columns).floorToDouble();
      Widget day(int number) {
        final iso = '2027-${_two(month)}-${_two(number)}';
        final count = counts[iso] ?? 0;
        final chosen = selected == iso;
        final current = today == iso;
        final foreground = chosen ? colors.onPrimary : colors.onSurface;
        return Semantics(
          key: ValueKey('kbm-day-$number'),
          label: '${_date(iso)} 2027${current ? ', hari ini' : ''}, $count sesi',
          button: true, selected: chosen, excludeSemantics: true, onTap: () => select(iso),
          child: SizedBox(width: width, child: Material(
            color: chosen ? colors.primary : Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
                side: current ? BorderSide(color: colors.primary) : BorderSide.none),
            child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => select(iso),
              child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (columns != 7) Text(weekdays[(first + number - 1) % 7],
                      style: theme.textTheme.labelSmall?.copyWith(color: foreground)),
                  Text('$number', style: theme.textTheme.titleSmall?.copyWith(color: foreground)),
                  SizedBox(height: 10, child: count == 0 ? null : Center(child: DecoratedBox(
                    decoration: BoxDecoration(color: chosen ? foreground : colors.primary, shape: BoxShape.circle),
                    child: const SizedBox.square(dimension: 6),
                  ))),
                ]),
              ),
            ),
          )),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Divider(),
        Text('Pilih tanggal • Titik menandai sesi', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Wrap(children: [
          if (columns == 7) ...[
            for (final name in weekdays) SizedBox(width: width, child: Center(
                child: Text(name, style: theme.textTheme.labelSmall))),
            for (var i = 0; i < first; i++) SizedBox(width: width),
          ],
          for (var i = 1; i <= length; i++) day(i),
        ]),
      ]);
    });
  }
}
