import 'package:flutter/material.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';

import '../../tugas/data/tugas_pkg.dart';

class StudentSummary extends StatelessWidget {
  const StudentSummary({super.key, required this.summary});
  final TugasHarianMeta summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final complete = summary.total > 0 && summary.selesai == summary.total;
    return PkgStagger(index: 0, id: ('student', summary.date), child: Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer,
      child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
        PkgProgressRing(value: summary.progress, child: Icon(
          complete ? Icons.emoji_events : Icons.auto_awesome,
          color: theme.colorScheme.onPrimaryContainer,
        )),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(complete ? 'Hebat, semua diajukan!' : 'Perjalananmu · ${summary.date}',
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
          PkgRollingNumber(summary.poinTerkumpul, format: (n) => '$n poin potensi',
              style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
          Text('${summary.selesai} dari ${summary.total} tugas diajukan · ${summary.sisa} tersisa',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
        ])),
      ])),
    ));
  }
}
