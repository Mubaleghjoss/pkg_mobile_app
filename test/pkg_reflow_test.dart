import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';

void main() {
  testWidgets('stable IDs move after removal, not on scroll; off snaps', (tester) async {
    final positions = PkgReflow();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget host(List<int> ids, {bool off = false}) => MaterialApp(
      home: MediaQuery(data: MediaQueryData(disableAnimations: off),
        child: Scaffold(body: ListView(controller: controller, children: [
          for (final (index, id) in ids.indexed)
            PkgReflowItem(key: ValueKey(id), list: positions, id: id, index: index,
              child: SizedBox(height: id == 1 ? 80 : 100, child: Text('item $id'))),
          const SizedBox(height: 1200),
        ]))),
    );
    double y() => tester.getTopLeft(find.text('item 2')).dy;
    await tester.pumpWidget(host([1, 2, 3]));
    expect(y(), 80);
    await tester.pumpWidget(host([2, 3]));
    expect(y(), 80);
    await tester.pump(const Duration(milliseconds: 80));
    expect(y(), inExclusiveRange(0, 80));
    await tester.pumpAndSettle();
    expect(y(), 0);
    controller.jumpTo(15);
    await tester.pump();
    expect(y(), -15);
    await tester.pumpWidget(host([2, 3]));
    expect(y(), -15);
    await tester.pumpWidget(host([1, 2, 3], off: true));
    expect(y(), 65);
  });

  testWidgets('sheet spring settles and returns selection after IME change', (tester) async {
    int? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () async {
        result = await showPkgSheet<int>(context, builder: (sheet) => TextButton(
          onPressed: () => Navigator.pop(sheet, 42), child: const Text('Pilih'),
        ));
      }, child: const Text('Buka'),
    )))));
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = FakeViewPadding(bottom: 200 * tester.view.devicePixelRatio);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('Pilih')).dy, lessThan(400));
    await tester.tap(find.text('Pilih'));
    await tester.pumpAndSettle();
    expect(result, 42);
  });
}
