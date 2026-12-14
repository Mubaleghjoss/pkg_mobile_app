import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({super.key, required this.mine, required this.text, this.sender, this.time});
  final bool mine;
  final String text;
  final String? sender;
  final DateTime? time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = mine ? colors.onPrimary : colors.onSurface;
    const rounded = Radius.circular(20);
    const tip = Radius.circular(4);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .85,
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: mine ? colors.primary : colors.surfaceContainerHigh,
              borderRadius: BorderRadius.only(topLeft: rounded, topRight: rounded,
                bottomLeft: mine ? rounded : tip, bottomRight: mine ? tip : rounded),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (sender != null) Text(mine ? 'Anda' : sender!, style: theme.textTheme.labelLarge?.copyWith(color: mine ? ink : colors.primary)),
              Text(text, style: theme.textTheme.bodyLarge?.copyWith(color: ink)),
              if (time != null) ...[
                const SizedBox(height: 4),
                Text(DateFormat('dd/MM/yyyy • HH:mm').format(time!), style: theme.textTheme.labelSmall?.copyWith(color: ink.withValues(alpha: .85))),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
