part of 'kbm_screen.dart';

class _PlanHeader extends StatelessWidget {
  const _PlanHeader(this.step);
  final int step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('KBM 2027 • Langkah ${step + 1} dari 3',
            style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
        Text(const ['Periode & libur', 'Materi PPG', 'Tinjau jadwal'][step],
            style: theme.textTheme.titleLarge),
        const SizedBox(height: 10),
        LinearProgressIndicator(value: (step + 1) / 3, borderRadius: BorderRadius.circular(4)),
      ]),
    );
  }
}

class _DraftSummary extends StatelessWidget {
  const _DraftSummary(this.id, this.labels);
  final String id;
  final List<String> labels;

  Future<void> copy(BuildContext context) async {
    var message = 'UUID draf disalin.';
    try {
      await Clipboard.setData(ClipboardData(text: id));
    } catch (_) {
      message = 'Gagal menyalin. Tekan lama UUID untuk menyalin secara manual.';
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final label in labels)
          DecoratedBox(
            decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12)),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(label, style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer))),
          ),
      ]),
      Row(children: [
        Expanded(child: Text('UUID untuk membuka kembali draf', style: theme.textTheme.labelLarge)),
        IconButton(tooltip: 'Salin UUID draf', onPressed: () => copy(context),
            icon: const Icon(Icons.copy_outlined, size: 20)),
      ]),
      SelectableText(id, style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
    ]);
  }
}

class _SavedDrafts extends StatelessWidget {
  const _SavedDrafts(this.plan);
  final _PlanningState plan;

  @override
  Widget build(BuildContext context) {
    final saved = plan.saved;
    final page = plan.savedPage;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.folder_open_outlined),
        label: Text(saved == null ? 'Draf tersimpan saya' : 'Tutup daftar draf'),
        onPressed: plan.busy ? null : () {
          if (saved == null) {
            plan.loadSaved(1);
          } else {
            plan.hideSaved();
          }
        },
      ),
      if (plan.busy) const LinearProgressIndicator(),
      if (plan.listFailed) const Text('Daftar belum tersedia. Coba lagi atau gunakan UUID di atas.'),
      if (saved != null) ...[
        if (saved.records.isEmpty) const Text('Tidak ada draf tersimpan di halaman ini.'),
        if (page > 1 || saved.more) Wrap(alignment: WrapAlignment.center, children: [
          IconButton(tooltip: 'Halaman sebelumnya', icon: const Icon(Icons.chevron_left),
            onPressed: plan.busy || page == 1 ? null : () => plan.loadSaved(page - 1)),
          Padding(padding: const EdgeInsets.all(12), child: Text('Halaman $page')),
          IconButton(tooltip: 'Halaman berikutnya', icon: const Icon(Icons.chevron_right),
            onPressed: plan.busy || !saved.more ? null : () => plan.loadSaved(page + 1)),
        ]),
        for (final item in saved.records) ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Semester ${item['semester']} • ${item['start_time']} WIB'),
          subtitle: Text('${item['created_at']} • ${item['id'].substring(0, 8)}'),
          trailing: const Icon(Icons.chevron_right),
          enabled: !plan.busy,
          onTap: () {
            plan.uuid.text = item['id'];
            plan.preview(reopen: true);
          },
        ),
      ],
    ]);
  }
}

class _TeacherGapNav extends StatelessWidget {
  const _TeacherGapNav(this.plan, this.total, this.index);
  final _PlanningState plan;
  final int total, index;

  @override
  Widget build(BuildContext context) => Column(children: [
    Text('Sesi tanpa guru • ${index + 1} dari $total', style: Theme.of(context).textTheme.titleMedium),
    Wrap(alignment: WrapAlignment.center, children: [
      IconButton(tooltip: 'Sesi sebelumnya', icon: const Icon(Icons.chevron_left),
        onPressed: plan.busy || index == 0 ? null : () => plan.showGap(index - 1)),
      TextButton(onPressed: plan.busy ? null : () => plan.showGap(null), child: const Text('Semua sesi')),
      IconButton(tooltip: 'Sesi berikutnya', icon: const Icon(Icons.chevron_right),
        onPressed: plan.busy || index + 1 == total ? null : () => plan.showGap(index + 1)),
    ]),
  ]);
}

class _PlanGaps extends StatelessWidget {
  const _PlanGaps(this.gaps);
  final List<dynamic> gaps;
  static final dated = RegExp(r'^(\d{4}-\d{2}-\d{2})\s+(.+)$');
  static const reasons = {
    'guru': 'Guru belum ditentukan',
    'ruang': 'Ruang belum tersedia',
    'kapasitas': 'Periksa kapasitas',
    'materi': 'Materi belum lengkap',
    'target': 'Target belum lengkap',
  };

  String describe(String detail) {
    final split = detail.indexOf(':');
    if (split < 0) return reasons[detail] ?? detail;
    final group = detail.substring(0, split).trim();
    final code = detail.substring(split + 1).trim();
    return '${_grade(group)} • ${reasons[code] ?? code}';
  }

  @override
  Widget build(BuildContext context) {
    final months = <String, Map<String, List<String>>>{};
    final other = <String>[];
    for (final gap in gaps) {
      final match = dated.firstMatch('$gap');
      final iso = match?[1];
      // DateTime.parse normalizes invalid days; don't silently move a gap.
      if (iso == null || DateTime.tryParse(iso)?.toIso8601String().startsWith(iso) != true) {
        other.add(reasons['$gap'] ?? '$gap');
        continue;
      }
      final days = months.putIfAbsent(iso.substring(0, 7), () => {});
      (days[iso] ??= []).add(describe(match![2]!));
    }
    final theme = Theme.of(context);
    Widget group(String label, int count, List<Widget> children) => ExpansionTile(
      key: PageStorageKey(label),
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text('$label • $count'),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: children,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${gaps.length} kendala jadwal', style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.error)),
      for (final month in months.keys.toList()..sort())
        group('${_months[int.parse(month.substring(5)) - 1]} ${month.substring(0, 4)}',
          months[month]!.values.expand((items) => items).length, [
            for (final day in months[month]!.keys.toList()..sort()) ...[
              const SizedBox(height: 8),
              Text(_date(day), style: theme.textTheme.labelLarge),
              for (final item in months[month]![day]!) Text(item),
            ],
          ]),
      if (other.isNotEmpty) group('Lainnya', other.length, [for (final item in other) Text(item)]),
    ]);
  }
}
