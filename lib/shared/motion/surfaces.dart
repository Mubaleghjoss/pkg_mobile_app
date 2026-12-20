import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'preferences.dart';

class PkgHeroLink extends StatelessWidget {
  const PkgHeroLink({super.key, required this.tag, required this.child});
  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) => HeroMode(
    enabled: PkgMotion.enabled(context), child: Hero(tag: tag, child: child),
  );
}

PageRoute<T> pkgRoute<T>(BuildContext context, {required WidgetBuilder builder, RouteSettings? settings}) {
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: PkgMotion.duration(context),
    reverseTransitionDuration: PkgMotion.duration(context, PkgMotion.exit),
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (context, animation, _, child) {
      if (PkgMotion.modeOf(context) == PkgMotionMode.off) return child;
      final progress = animation.drive(CurveTween(curve: PkgMotion.ease));
      return FadeTransition(opacity: progress, child: !PkgMotion.enabled(context) ? child :
        SlideTransition(position: progress.drive(Tween(begin: const Offset(0, .035), end: Offset.zero)), child: child));
    },
  );
}

/// Leave drag/fling physics and controller disposal to the framework. A
/// critically damped spring adds a small lift only during the initial reveal.
Future<T?> showPkgSheet<T>(BuildContext context, {required WidgetBuilder builder}) {
  final animate = PkgMotion.enabled(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: animate,
    enableDrag: animate,
    sheetAnimationStyle: animate ? const AnimationStyle(
      duration: PkgMotion.enter, reverseDuration: PkgMotion.exit,
    ) : AnimationStyle.noAnimation,
    builder: (context) {
      final content = Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(top: false, child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, animate ? 0 : 20, 20, 20),
          child: builder(context),
        )),
      );
      if (!animate || !PkgMotion.enabled(context)) return content;
      final spring = SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 625, damping: 50), 12, 0, 0,
      );
      return TweenAnimationBuilder<double>(
        duration: const Duration(milliseconds: 360),
        tween: Tween(begin: 0, end: 1), child: content,
        builder: (_, t, child) => Transform.translate(
          offset: Offset(0, t == 1 ? 0 : spring.x(t * .36)), child: child,
        ),
      );
    },
  );
}

class PkgLoadingRows extends StatelessWidget {
  const PkgLoadingRows({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label, liveRegion: true,
    child: ListView(padding: const EdgeInsets.all(16), children: const [
      PkgSkeleton(height: 88), SizedBox(height: 12),
      PkgSkeleton(height: 72), SizedBox(height: 12),
      PkgSkeleton(height: 72),
    ]),
  );
}

class PkgSkeleton extends StatefulWidget {
  const PkgSkeleton({super.key, this.width, this.height = 18});
  final double? width;
  final double height;

  @override
  State<PkgSkeleton> createState() => _PkgSkeletonState();
}

class _PkgSkeletonState extends State<PkgSkeleton> with SingleTickerProviderStateMixin {
  late final _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 1450));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PkgMotion.enabled(context) && TickerMode.valuesOf(context).enabled) {
      if (!_shine.isAnimating) _shine.repeat();
    } else {
      _shine.stop();
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final base = colors.surfaceContainerHighest;
    final block = Container(
      width: widget.width ?? double.infinity, height: widget.height,
      decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(10)),
    );
    if (!_shine.isAnimating) return block;
    return RepaintBoundary(child: AnimatedBuilder(
      animation: _shine, child: block,
      builder: (_, child) {
        final x = _shine.value * 4 - 2;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(x - 1, -.2), end: Alignment(x + 1, .2),
            colors: [base, colors.surface, base],
          ).createShader(bounds),
          child: child,
        );
      },
    ));
  }
}

class PkgRefresh extends StatelessWidget {
  const PkgRefresh({super.key, required this.onRefresh, required this.child});
  final RefreshCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (!PkgMotion.enabled(context)) {
      return RefreshIndicator.noSpinner(onRefresh: onRefresh, child: child);
    }
    return RefreshIndicator.adaptive(
      backgroundColor: colors.primary, color: colors.tertiaryContainer,
      semanticsLabel: 'Segarkan', onRefresh: onRefresh, child: child,
    );
  }
}
