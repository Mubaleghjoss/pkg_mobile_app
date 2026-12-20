import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/core/api_config.dart';

void main() {
  testWidgets('only active admin hub opens fixed browser paths without credentials', (tester) async {
    const channel = MethodChannel('pkgenerus/admin-browser');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> mount(bool allowed) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AdminTasksHub(canManageBinaan: allowed)),
    ));
    await mount(false);
    expect(find.byIcon(Icons.open_in_browser), findsNothing);
    await mount(true);
    if (ApiConfig.staging) {
      expect(find.text('Atur Binaan'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Operasional admin Web');
      await tester.pumpAndSettle();
      expect(find.text('Menu tidak ditemukan.'), findsOneWidget);
      expect(find.byIcon(Icons.open_in_browser), findsNothing);
      expect(calls, isEmpty);
      return;
    }
    await tester.dragUntilVisible(find.text('Kelola jadwal presensi'),
        find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    const paths = ['attendance', 'agenda', 'student-qr', 'rpp', 'quran'];
    for (var i = 0; i < paths.length; i++) {
      final icon = find.byIcon(Icons.open_in_browser).at(i);
      await tester.ensureVisible(icon);
      await tester.tap(icon);
      await tester.pump();
      expect(calls.last.method, 'openOperation');
      expect(calls.last.arguments, {'url': ApiConfig.webUrl('/mobile/admin/operations/${paths[i]}')});
    }
  });
}
