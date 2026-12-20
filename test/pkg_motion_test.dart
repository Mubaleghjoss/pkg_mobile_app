import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget host(Widget child, {PkgMotionMode mode = PkgMotionMode.system, bool disabled = false}) => MaterialApp(
  builder: (_, navigator) => MediaQuery(
    data: MediaQueryData(disableAnimations: disabled, size: const Size(800, 600)),
    child: PkgMotionScope(preferences: MotionPreferences(mode: mode), child: navigator!),
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  test('motion and haptic preferences persist independently', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(motionProvider.notifier);
    await controller.setMode(PkgMotionMode.reduce);
    await controller.setHaptics(false);
    final saved = await MotionPreferences.load();
    expect(saved.mode, PkgMotionMode.reduce);
    expect(saved.haptics, isFalse);
  });

  testWidgets('platform opt-out wins and stops ongoing effects', (tester) async {
    const content = Column(children: [
      PkgSkeleton(), PkgRollingNumber(72), PkgProgressRing(value: .5),
      PkgAchievement('Selesai'),
    ]);
    await tester.pumpWidget(host(content));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.bySemanticsLabel('72'), findsOneWidget);
    expect(find.bySemanticsLabel('50%'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(host(content, disabled: true, mode: PkgMotionMode.reduce));
    await tester.pumpAndSettle();
    expect(find.text('72'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    expect(PkgMotion.modeOf(tester.element(find.text('72'))), PkgMotionMode.off);
  });

  testWidgets('async action locks, does not celebrate false/errors and handles disposal', (tester) async {
    var calls = 0;
    var errors = 0;
    var pending = Completer<bool>();
    final button = PkgAsyncButton(label: 'Kirim', onPressed: () {
      calls++;
      return pending.future;
    }, onError: (_, _) => errors++);
    await tester.pumpWidget(host(button, mode: PkgMotionMode.off));
    final tap = find.byType(FilledButton);
    await tester.tap(tap);
    await tester.tap(tap);
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Memproses'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Kirim'), findsOneWidget);
    pending = Completer<bool>();
    await tester.tap(tap);
    pending.completeError(StateError('test'));
    await tester.pumpAndSettle();
    expect(errors, 1);
    expect(find.text('Berhasil'), findsNothing);
    pending = Completer<bool>();
    await tester.tap(tap);
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Berhasil'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    pending = Completer<bool>();
    await tester.tap(tap);
    await tester.pumpWidget(const SizedBox());
    pending.complete(true);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('stagger waits 40ms per index, skips seventh and does not replay', (tester) async {
    const rows = Column(children: [
      PkgStagger(index: 5, id: 'a', child: Text('A')),
      PkgStagger(index: 6, id: 'b', child: Text('B')),
    ]);
    double opacity(String text) => tester.widget<FadeTransition>(find.ancestor(
      of: find.text(text), matching: find.byType(FadeTransition),
    ).first).opacity.value;
    await tester.pumpWidget(host(rows));
    await tester.pump(const Duration(milliseconds: 190));
    expect(opacity('A'), 0);
    expect(opacity('B'), 1);
    await tester.pump(const Duration(milliseconds: 30));
    expect(opacity('A'), greaterThan(0));
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pumpWidget(host(rows));
    expect(opacity('A'), 1);
  });

  testWidgets('compact sheet returns selection and routes support opt-out', (tester) async {
    bool? result;
    await tester.pumpWidget(host(Builder(builder: (context) => TextButton(
      onPressed: () async {
        result = await showPkgSheet<bool>(context, builder: (context) => TextButton(
          onPressed: () => Navigator.pop(context, true), child: const Text('Pilih'),
        ));
      }, child: const Text('Buka'),
    )), mode: PkgMotionMode.off));
    final route = pkgRoute<void>(tester.element(find.text('Buka')), builder: (_) => const SizedBox());
    expect(route.transitionDuration, Duration.zero);
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
