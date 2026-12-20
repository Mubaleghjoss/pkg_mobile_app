import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../motion/motion.dart';

/// Horizontal padding for scrollable content, based on available pane width.
EdgeInsets pkgPagePadding(double width, {double maxWidth = 960, double bottom = 24}) {
  final gutter = width >= 600 ? 24.0 : 16.0;
  final side = ((width - maxWidth) / 2).clamp(gutter, double.infinity).toDouble();
  return EdgeInsets.fromLTRB(side, gutter, side, bottom);
}

/// Brand banner with no fixed height. The optional leading widget sits above
/// the title to keep the full line width available at large text sizes.
class PkgHero extends StatelessWidget {
  const PkgHero({super.key, required this.title, this.subtitle, this.leading});

  final String title;
  final String? subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final banner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: theme.brightness == Brightness.dark
              ? const [Color(0xFF133D35), Color(0xFF005456)]
              : const [Color(0xFF00493D), Color(0xFF00676B)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: leading ?? Container(
              height: 4,
              width: 36,
              decoration: BoxDecoration(color: PkgTheme.gold, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white)),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: PkgTheme.gold)),
          ],
        ],
      ),
    );
    return PkgStagger(index: 0, id: ('banner', title), child: banner);
  }
}

class PkgSectionTitle extends StatelessWidget {
  const PkgSectionTitle(this.title, {super.key, this.icon});

  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Row(children: [
      if (icon != null) ...[
        Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 10),
      ],
      Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
    ]),
  );
}

/// Intrinsic-height rows: no grid aspect ratio or clipped labels on zoom.
class PkgGrid extends StatelessWidget {
  const PkgGrid({super.key, required this.children, this.maxColumns = 4, this.minWidth = 144})
      : assert(maxColumns > 0), assert(minWidth > 0);

  final List<Widget> children;
  final int maxColumns;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    const gap = 12.0;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final width = constraints.maxWidth;
    final count = ((width + gap) / (minWidth * scale + gap)).floor().clamp(1, maxColumns);
    final cell = (width - (count - 1) * gap) / count;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final (index, child) in children.indexed)
          SizedBox(width: cell, child: index >= 6 ? child : PkgStagger(
            index: index, id: ('grid', key, child.key ?? index), child: child,
          )),
      ],
    );
  });
}
