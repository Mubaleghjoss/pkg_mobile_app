import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PkgMotionMode { system, reduce, off }

@immutable
class MotionPreferences {
  const MotionPreferences({this.mode = PkgMotionMode.system, this.haptics = true});
  final PkgMotionMode mode;
  final bool haptics;

  static Future<MotionPreferences> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return MotionPreferences(
        mode: PkgMotionMode.values.asNameMap()[prefs.getString('motion_mode')] ?? PkgMotionMode.system,
        haptics: prefs.getBool('motion_haptics') ?? true,
      );
    } catch (_) {
      return const MotionPreferences(mode: PkgMotionMode.off, haptics: false);
    }
  }
}

final initialMotionProvider = Provider((ref) => const MotionPreferences());
final motionProvider = NotifierProvider<MotionController, MotionPreferences>(MotionController.new);

class MotionController extends Notifier<MotionPreferences> {
  @override
  MotionPreferences build() => ref.watch(initialMotionProvider);

  Future<void> setMode(PkgMotionMode mode) async {
    state = MotionPreferences(mode: mode, haptics: state.haptics);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('motion_mode', mode.name);
  }

  Future<void> setHaptics(bool enabled) async {
    state = MotionPreferences(mode: state.mode, haptics: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('motion_haptics', enabled);
  }
}

/// Merge the platform flags before propagating the app's opt-out to legacy UI.
class PkgMotionScope extends StatelessWidget {
  const PkgMotionScope({super.key, required this.preferences, required this.child});
  final MotionPreferences preferences;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final mode = media.disableAnimations || media.accessibleNavigation
        ? PkgMotionMode.off : preferences.mode;
    return MediaQuery(
      data: media.copyWith(disableAnimations: mode != PkgMotionMode.system),
      child: _Policy(mode, preferences.haptics && mode != PkgMotionMode.off, child),
    );
  }
}

class _Policy extends InheritedWidget {
  const _Policy(this.mode, this.haptics, Widget child) : super(child: child);
  final PkgMotionMode mode;
  final bool haptics;

  @override
  bool updateShouldNotify(_Policy oldWidget) => mode != oldWidget.mode || haptics != oldWidget.haptics;
}

abstract final class PkgMotion {
  static const enter = Duration(milliseconds: 240);
  static const exit = Duration(milliseconds: 150);
  static const reduced = Duration(milliseconds: 90);
  static const ease = Curves.easeOutCubic;

  static PkgMotionMode modeOf(BuildContext context) {
    final policy = context.dependOnInheritedWidgetOfExactType<_Policy>();
    if (MediaQuery.accessibleNavigationOf(context)) return PkgMotionMode.off;
    if (MediaQuery.disableAnimationsOf(context) && policy?.mode != PkgMotionMode.reduce) {
      return PkgMotionMode.off;
    }
    return policy?.mode ?? PkgMotionMode.system;
  }

  static bool enabled(BuildContext context) => modeOf(context) == PkgMotionMode.system;

  static Duration duration(BuildContext context, [Duration normal = enter]) => switch (modeOf(context)) {
    PkgMotionMode.system => normal,
    PkgMotionMode.reduce => reduced,
    PkgMotionMode.off => Duration.zero,
  };

  static Future<void> haptic(BuildContext context, {bool success = false}) async {
    if (!context.mounted || modeOf(context) == PkgMotionMode.off ||
        !(context.getInheritedWidgetOfExactType<_Policy>()?.haptics ?? true)) {
      return;
    }
    try {
      if (success) {
        await HapticFeedback.lightImpact();
      } else {
        await HapticFeedback.selectionClick();
      }
    } on PlatformException {
      // Feedback is optional, never fail the triggering action.
    } on MissingPluginException {
      // Unsupported host.
    }
  }
}
