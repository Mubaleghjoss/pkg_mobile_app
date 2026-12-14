import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/notifications/local_notifications.dart';

class _Plugin implements FlutterLocalNotificationsPlugin {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #resolvePlatformSpecificImplementation) {
      return null;
    }
    return super.noSuchMethod(invocation);
  }

  final firstInitialization = Completer<bool?>();
  void Function(NotificationResponse)? onResponse;
  int initializationCalls = 0;
  int launchReads = 0;

  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    void Function(NotificationResponse)? onDidReceiveNotificationResponse,
    void Function(NotificationResponse)? onDidReceiveBackgroundNotificationResponse,
  }) async {
    onResponse = onDidReceiveNotificationResponse;
    initializationCalls++;
    return initializationCalls == 1 ? await firstInitialization.future : true;
  }

  @override
  Future<NotificationAppLaunchDetails?> getNotificationAppLaunchDetails() async {
    launchReads++;
    return NotificationAppLaunchDetails(
      true,
      notificationResponse: NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: '/tugas',
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Laravel category contract, fallback, and actions only on inbox alerts', () {
    const expected = {
      'chat': 'pkg_chat', 'task': 'pkg_task', 'submission': 'pkg_task',
      'verification': 'pkg_success', 'achievement': 'pkg_success',
      'attendance': 'pkg_reminder', 'reminder': 'pkg_reminder',
      'announcement': 'pkg_info', 'material': 'pkg_info',
    };
    for (final entry in expected.entries) {
      final tone = NotificationTone.forCategory(entry.key);
      final alert = tone.details(actionable: true);
      expect(alert.channelId, '${entry.value}_v1');
      expect(alert.sound?.sound, entry.value);
      expect(alert.actions!.map((a) => a.id), ['open_notification', 'dismiss']);
      expect(alert.actions!.first.showsUserInterface, isTrue);
      expect(alert.actions!.last.showsUserInterface, isFalse);
      expect(alert.actions!.last.cancelNotification, isTrue);
      expect(tone.details(actionable: false).actions, isNull);
    }
    for (final value in [null, 42, 'unknown', 'pkg_chat']) {
      final legacy = NotificationTone.forCategory(value).details(actionable: true);
      expect(legacy.channelId, 'pkg_aktivitas');
      expect(legacy.sound, isNull);
    }
  });

  test('only open action with valid inbox key routes, not dismiss or arbitrary paths', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final plugin = _Plugin()..firstInitialization.complete(true);
    final opened = <String>[];
    final service = FlutterLocalNotifikasi(plugin);
    service.setRouteHandler(opened.add, onLaunch: (_) {});
    await service.init();
    void tap(String id, String path) => plugin.onResponse!(NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotificationAction,
      actionId: id, payload: path,
    ));
    tap('dismiss', '/notifications/72');
    tap('open_notification', '/tasks');
    tap('open_notification', '/notifications/001');
    tap('open_notification', '/notifications/9999999999999999999');
    tap('open_notification', '/notifications/72');
    expect(opened, ['/notifications/72']);
  });

  test('shares initialization, retries failure and handles one cold launch', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final plugin = _Plugin();
    final service = FlutterLocalNotifikasi(plugin);
    final opened = <String>[];
    final launched = <String>[];
    service.setRouteHandler(opened.add, onLaunch: launched.add);

    final first = service.init();
    expect(service.init(), same(first));
    plugin.firstInitialization.completeError(StateError('plugin unavailable'));
    await first;
    expect(plugin.launchReads, 0);

    await service.init();
    await service.init();
    expect(plugin.initializationCalls, 2);
    expect(plugin.launchReads, 1);
    expect(launched, ['/tugas']);
    expect(opened, isEmpty);

    plugin.onResponse!(NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: '//example.invalid',
    ));
    expect(opened, isEmpty);

    service.setRouteHandler(null);
    plugin.onResponse!(NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: '/tugas',
    ));
    expect(opened, isEmpty);
  });
}
