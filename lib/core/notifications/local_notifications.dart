import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../display_text.dart';

// Keep in sync with PkgApplication (also runs on background-only launches).
enum NotificationTone {
  chat('pkg_chat', 'Pesan'),
  task('pkg_task', 'Tugas & pengajuan'),
  success('pkg_success', 'Verifikasi & pencapaian'),
  reminder('pkg_reminder', 'Presensi & pengingat'),
  info('pkg_info', 'Pengumuman & materi'),
  legacy(null, 'Aktivitas PKGenerus');

  const NotificationTone(this.raw, this.label);
  final String? raw;
  final String label;
  String get channelId => raw == null ? 'pkg_aktivitas' : '${raw}_v1';

  static NotificationTone forCategory(Object? category) => switch (category) {
    'chat' => chat,
    'task' || 'submission' => task,
    'verification' || 'achievement' => success,
    'attendance' || 'reminder' => reminder,
    'announcement' || 'material' => info,
    _ => legacy,
  };

  AndroidNotificationDetails details({required bool actionable}) =>
      AndroidNotificationDetails(
        channelId,
        label,
        importance: Importance.high,
        priority: Priority.high,
        sound: raw == null ? null : RawResourceAndroidNotificationSound(raw!),
        actions: actionable ? const [
          AndroidNotificationAction('open_notification', 'Buka',
              showsUserInterface: true, cancelNotification: true),
          AndroidNotificationAction('dismiss', 'Tutup', cancelNotification: true),
        ] : null,
      );
}

// ActionBroadcastReceiver cancels locally. Never route or mark read here.
@pragma('vm:entry-point')
void dismissNotification(NotificationResponse response) {}

abstract class NotifikasiLokal {
  Future<void> init();

  Future<void> tampilkan({
    required int id,
    required String judul,
    required String isi,
  });
}

extension NotifikasiRouteHandlerExtension on NotifikasiLokal {
  void setRouteHandler(
    void Function(String route)? handler, {
    void Function(String route)? onLaunch,
  }) {
    if (this is FlutterLocalNotifikasi) {
      (this as FlutterLocalNotifikasi).setRouteHandler(handler, onLaunch: onLaunch);
    }
  }

  Future<void> tampilkanDenganRute({
    required int id,
    required String judul,
    required String isi,
    required String route,
    NotificationTone tone = NotificationTone.legacy,
  }) async {
    if (this is FlutterLocalNotifikasi) {
      await (this as FlutterLocalNotifikasi).tampilkanDenganRute(
        id: id,
        judul: judul,
        isi: isi,
        route: route,
        tone: tone,
      );
    } else {
      await tampilkan(id: id, judul: judul, isi: isi);
    }
  }
}

class FlutterLocalNotifikasi implements NotifikasiLokal {
  FlutterLocalNotifikasi([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();


  final FlutterLocalNotificationsPlugin _plugin;
  void Function(String route)? _routeHandler;
  void Function(String route)? _launchHandler;
  bool _siap = false;
  bool _launchChecked = false;
  Future<void>? _initializing;

  void setRouteHandler(
    void Function(String route)? handler, {
    void Function(String route)? onLaunch,
  }) {
    _routeHandler = handler;
    _launchHandler = onLaunch ?? handler;
  }

  @override
  Future<void> init() {
    if (_siap || kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return Future<void>.value();
    }
    return _initializing ??= _init().whenComplete(() => _initializing = null);
  }

  Future<void> _init() async {
    try {
      final initialized = await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _handleResponse,
        onDidReceiveBackgroundNotificationResponse: dismissNotification,
      );
      if (initialized == false) return;
      if (!_launchChecked) {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        _launchChecked = true;
        if (launch?.didNotificationLaunchApp ?? false) {
          _handleResponse(launch?.notificationResponse, launched: true);
        }
      }
      // PkgApplication provisions all channels, including the legacy fallback.
      _siap = true;
    } catch (_) {
      debugPrint('NotifikasiLokal.init gagal; dapat dicoba kembali.');
    }
  }

  Future<void> clear() async {
    try {
      await _plugin.cancelAll();
    } catch (_) {
      debugPrint('Tidak dapat membersihkan notifikasi.');
    }
  }

  void _handleResponse(NotificationResponse? response, {bool launched = false}) {
    if (response == null) return;
    final route = response.payload;
    if (response.notificationResponseType == NotificationResponseType.selectedNotificationAction &&
        (response.actionId != 'open_notification' || !_inboxRoute(route))) {
      return;
    }
    if (route != null && route.startsWith('/') && !route.startsWith('//')) {
      (launched ? _launchHandler : _routeHandler)?.call(route);
    }
  }

  @override
  Future<void> tampilkan({
    required int id,
    required String judul,
    required String isi,
  }) async {
    await _tampilkan(id: id, judul: judul, isi: isi);
  }

  Future<void> tampilkanDenganRute({
    required int id,
    required String judul,
    required String isi,
    required String route,
    NotificationTone tone = NotificationTone.legacy,
  }) async {
    await _tampilkan(id: id, judul: judul, isi: isi, route: route, tone: tone);
  }

  bool _inboxRoute(String? route) {
    final match = RegExp(r'^/notifications/([1-9][0-9]{0,18})$').firstMatch(route ?? '');
    return match != null && int.tryParse(match[1]!) != null;
  }

  Future<void> testSound(NotificationTone tone) => _tampilkan(
    id: 0x70000000 + tone.index,
    judul: 'Tes bunyi PKGenerus',
    isi: '${tone.label} • Hanya di perangkat ini.',
    tone: tone,
  );

  Future<void> _tampilkan({
    required int id,
    required String judul,
    required String isi,
    String? route,
    NotificationTone tone = NotificationTone.legacy,
  }) async {
    await init();
    if (!_siap) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android &&
          await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled() != true) {
        return;
      }
      await _plugin.show(
        id,
        displayText(judul),
        displayText(isi),
        NotificationDetails(
          android: tone.details(actionable: _inboxRoute(route)),
          iOS: const DarwinNotificationDetails(),
        ),
        payload: route,
      );
    } catch (_) {
      debugPrint('NotifikasiLokal.tampilkan gagal.');
    }
  }
}

class NotifikasiLokalNoop implements NotifikasiLokal {
  const NotifikasiLokalNoop();

  @override
  Future<void> init() async {}

  @override
  Future<void> tampilkan({
    required int id,
    required String judul,
    required String isi,
  }) async {}
}

Future<void> tampilkanDenganRute({
  required NotifikasiLokal notifikasi,
  required int id,
  required String judul,
  required String isi,
  required String route,
  NotificationTone tone = NotificationTone.legacy,
}) async {
  await notifikasi.tampilkanDenganRute(
    id: id,
    judul: judul,
    isi: isi,
    route: route,
    tone: tone,
  );
}
