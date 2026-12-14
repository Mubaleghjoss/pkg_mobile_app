import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/notifications/local_notifications.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';
import 'package:pkgenerus_app/features/notifications/settings.dart';

class _TestAlerts extends FlutterLocalNotifikasi {
  final tested = <NotificationTone>[];

  @override
  Future<void> testSound(NotificationTone tone) async {
    tested.add(tone);
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('local test and Android settings use selected tone ($brightness)', (tester) async {
      const push = MethodChannel('pkgenerus/push');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(push, (call) async {
        calls.add(call);
        return call.method == 'status' ? 'granted' : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(push, null));
      final alerts = _TestAlerts();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          notificationApiProvider.overrideWithValue(null),
          notifikasiLokalProvider.overrideWithValue(alerts),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const NotificationSettingsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final picker = find.byType(DropdownButtonFormField<NotificationTone>);
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tugas & pengajuan').last);
      await tester.pumpAndSettle();
      for (final label in ['Tes bunyi notifikasi', 'Pengaturan kanal Android']) {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      expect(alerts.tested, [NotificationTone.task]);
      expect(calls.map((call) => call.method), ['status', 'channelSettings']);
      expect(calls.last.arguments, 'pkg_task_v1');
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
