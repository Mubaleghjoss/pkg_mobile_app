import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/shared/widgets/pkg_splash_screen.dart';

void main() {
  final feedback = find.textContaining('Sedang memeriksa sesi');

  testWidgets('shows session feedback only after a prolonged startup', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PkgSplashScreen()));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(feedback, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(feedback, findsOneWidget);
  });

  testWidgets('cancels delayed feedback when startup finishes quickly', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PkgSplashScreen()));
    await tester.pumpWidget(const MaterialApp(home: Text('Masuk')));
    await tester.pump(const Duration(seconds: 3));
    expect(feedback, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
