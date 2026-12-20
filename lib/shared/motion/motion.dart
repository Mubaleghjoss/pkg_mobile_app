import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'preferences.dart';
export 'preferences.dart';
export 'surfaces.dart';
export 'reflow.dart';

/// Decorates an existing tappable control without competing for its gestures.
class PkgPress extends StatefulWidget {
  const PkgPress({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<PkgPress> createState() => _PkgPressState();
}

class _PkgPressState extends State<PkgPress> with SingleTickerProviderStateMixin {
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  bool _active = false;

  void _sync() {
    _active = widget.enabled && PkgMotion.enabled(context);
    if (!_active) _scale.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PkgPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _spring(double target) {
    if (!_active) return;
    _scale.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 550, damping: 35),
      _scale.value, target, _scale.velocity,
    ));
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _spring(.966),
    onPointerUp: (_) => _spring(1),
    onPointerCancel: (_) => _spring(1),
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}

/// Give lazy lists a stable, page-unique id per row. Only the first six enter.
class PkgStagger extends StatefulWidget {
  const PkgStagger({super.key, required this.index, required this.id, required this.child});
  final int index;
  final Object id;
  final Widget child;

  @override
  State<PkgStagger> createState() => _PkgStaggerState();
}

class _PkgStaggerState extends State<PkgStagger> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = PkgMotion.enabled(context);
    if (!enabled) _controller.value = 1;
    if (_started) return;
    _started = true;
    final index = widget.index;
    if (index < 0 || index >= 6) return;
    final bucket = PageStorage.maybeOf(context);
    final key = (PkgStagger, widget.id);
    if (bucket?.readState(context, identifier: key) == true) return;
    bucket?.writeState(context, true, identifier: key);
    if (enabled) {
      _controller.duration = PkgMotion.enter + Duration(milliseconds: 40 * index);
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final delay = widget.index.clamp(0, 5) * 40;
    final progress = _controller.drive(CurveTween(curve: Interval(
      delay / (delay + PkgMotion.enter.inMilliseconds), 1, curve: PkgMotion.ease,
    )));
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: progress.drive(Tween(begin: const Offset(0, .06), end: Offset.zero)),
        child: widget.child,
      ),
    );
  }
}

/// Use distinct child keys when replacing content.
class PkgSwap extends StatelessWidget {
  const PkgSwap({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (PkgMotion.modeOf(context) == PkgMotionMode.off) return child;
    final content = AnimatedSwitcher(
      duration: PkgMotion.duration(context),
      reverseDuration: PkgMotion.duration(context, PkgMotion.exit),
      switchInCurve: PkgMotion.ease,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [
          for (final old in previous) IgnorePointer(child: ExcludeSemantics(child: old)),
          ?current,
        ],
      ),
      child: child,
    );
    if (!PkgMotion.enabled(context)) return content;
    return AnimatedSize(
      duration: PkgMotion.enter, reverseDuration: PkgMotion.exit,
      curve: PkgMotion.ease, child: content,
    );
  }
}

class PkgAsyncButton extends StatefulWidget {
  const PkgAsyncButton({super.key, required this.label, required this.onPressed,
    this.onError, this.icon});
  final String label;
  final IconData? icon;
  /// Return true only for a confirmed success. False restores idle immediately.
  final Future<bool> Function()? onPressed;
  final void Function(Object, StackTrace)? onError;

  @override
  State<PkgAsyncButton> createState() => _PkgAsyncButtonState();
}

enum _Phase { idle, busy, success }

class _PkgAsyncButtonState extends State<PkgAsyncButton> {
  _Phase _phase = _Phase.idle;
  Timer? _reset;

  Future<void> _run() async {
    final action = widget.onPressed;
    if (action == null || _phase != _Phase.idle) return;
    setState(() => _phase = _Phase.busy);
    bool success;
    try {
      success = await action();
    } catch (error, trace) {
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      final handler = widget.onError;
      if (handler != null) {
        handler(error, trace);
      } else {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Belum berhasil. Silakan coba lagi.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _phase = success ? _Phase.success : _Phase.idle);
    if (!success) return;
    unawaited(PkgMotion.haptic(context, success: true));
    _reset = Timer(const Duration(milliseconds: 1100), () {
      setState(() => _phase = _Phase.idle);
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idle = _phase == _Phase.idle;
    final enabled = idle && widget.onPressed != null;
    final label = switch (_phase) {
      _Phase.idle => widget.label,
      _Phase.busy => 'Memproses',
      _Phase.success => 'Berhasil',
    };
    final icon = switch (_phase) {
      _Phase.idle => widget.icon,
      _Phase.busy => Icons.hourglass_top,
      _Phase.success => Icons.check_circle_outline,
    };
    final colors = Theme.of(context).colorScheme;
    return PkgPress(
      enabled: enabled,
      child: FilledButton(
        onPressed: enabled ? _run : null,
        style: FilledButton.styleFrom(
          animationDuration: PkgMotion.duration(context),
          enableFeedback: false,
          disabledBackgroundColor: idle ? null : colors.primary,
          disabledForegroundColor: idle ? null : colors.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(idle ? 16 : 32)),
        ),
        child: Semantics(
          liveRegion: !idle, label: label, excludeSemantics: true,
          child: PkgSwap(child: Row(
            key: ValueKey(_phase), mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                if (_phase == _Phase.busy && PkgMotion.enabled(context))
                  SizedBox.square(dimension: 18, child: CircularProgressIndicator(
                    color: colors.onPrimary, strokeWidth: 2,
                  ))
                else Icon(icon, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label)),
            ],
          )),
        ),
      ),
    );
  }
}

class PkgRollingNumber extends StatelessWidget {
  const PkgRollingNumber(this.value, {super.key, this.style, this.format});
  final int value;
  final TextStyle? style;
  final String Function(int)? format;

  String _text(int number) => format?.call(number) ?? '$number';

  @override
  Widget build(BuildContext context) => Semantics(
    label: _text(value), excludeSemantics: true,
    child: !PkgMotion.enabled(context) ? Text(_text(value), style: style)
        : TweenAnimationBuilder<int>(
            tween: IntTween(begin: 0, end: value), duration: PkgMotion.enter,
            curve: PkgMotion.ease,
            builder: (_, n, _) => Text(_text(n), style: style),
          ),
  );
}

class PkgProgressRing extends StatelessWidget {
  const PkgProgressRing({super.key, required this.value, this.size = 56, this.child});
  final double value;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final target = value.clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    Widget ring(double n) => CircularProgressIndicator(
      value: n, strokeCap: StrokeCap.round, backgroundColor: colors.surfaceContainerHighest,
    );
    return SizedBox.square(dimension: size, child: Stack(alignment: Alignment.center, children: [
      Positioned.fill(child: Semantics(
        label: '${(target * 100).round()}%', excludeSemantics: true,
        child: !PkgMotion.enabled(context) ? ring(target) : TweenAnimationBuilder<double>(
          duration: PkgMotion.enter, curve: PkgMotion.ease,
          tween: Tween(begin: 0.0, end: target), builder: (_, n, _) => ring(n),
        ),
      )),
      ?child,
    ]));
  }
}

class PkgAchievement extends StatelessWidget {
  const PkgAchievement(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final badge = Semantics(liveRegion: true, child: Chip(
      backgroundColor: colors.tertiaryContainer,
      avatar: Icon(Icons.emoji_events_rounded, color: colors.onTertiaryContainer),
      label: Text(label, style: TextStyle(color: colors.onTertiaryContainer)),
    ));
    if (!PkgMotion.enabled(context)) return badge;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .86, end: 1), duration: PkgMotion.enter,
      curve: Curves.easeOutBack, child: badge,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    );
  }
}
