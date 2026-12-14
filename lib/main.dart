import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api_config.dart';

import 'app/navigation/notification_focus.dart';
import 'app/navigation/notification_navigation.dart';
import 'app/providers.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'app/theme_controller.dart';
import 'core/notifications/fcm_push_service.dart';
import 'core/notifications/local_notifications.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/notifications/notification_center.dart';

Future<void> main() async {
  if (!ApiConfig.validEnvironment) throw StateError('Invalid API environment');
  if (ApiConfig.staging) SharedPreferences.setPrefix('pkg_staging.');
  WidgetsFlutterBinding.ensureInitialized();
  // WAJIB sebelum runApp: seluruh layar (Verifikasi, Materi, Quran, Tugas)
  // memformat tanggal dengan `DateFormat(..., 'id')`. Tanpa pemanggilan ini
  // `intl` melempar LocaleDataException dan widget-nya gagal build
  // (terbukti di emulator: layar Verifikasi jadi merah).
  await initializeDateFormatting('id');
  Intl.defaultLocale = 'id';

  runApp(const ProviderScope(child: PkgApp()));
  if (!ApiConfig.staging) unawaited(warmUpFirebaseMessaging());
}

class PkgApp extends ConsumerStatefulWidget {
  const PkgApp({super.key});

  @override
  ConsumerState<PkgApp> createState() => _PkgAppState();
}

class _PkgAppState extends ConsumerState<PkgApp> {
  late final NotifikasiLokal _notifications;
  late final FcmPushService _fcm;
  late final AppLifecycleListener _lifecycle;
  String? _pendingStartupRoute;
  bool _acceptColdLocalTap = true;

  @override
  void initState() {
    super.initState();
    _notifications = ref.read(notifikasiLokalProvider);
    _fcm = ref.read(fcmPushServiceProvider);
    _notifications.setRouteHandler(
      _onNotificationRoute,
      onLaunch: (route) {
        if (_acceptColdLocalTap) _onNotificationRoute(route);
      },
    );
    _fcm.setRouteHandler(_onNotificationRoute);
    _fcm.allowForeground = (id) async {
      if (!mounted) return false;
      final center = ref.read(notificationCenterProvider);
      unawaited(center.refresh());
      final row = await center.resolve(id);
      if (!mounted || row == null || !row.unread || center != ref.read(notificationCenterProvider)) return false;
      final location = ref.read(routerProvider).state.uri;
      final target = row.target;
      if (target != null && target.type.startsWith('chat_')) {
        final destination = notificationTarget(target, ref.read(authControllerProvider));
        if (location == Uri.parse(destination)) return false;
      }
      return location.path != '/notifications';
    };
    ref.listenManual(authControllerProvider, (previous, next) {
      final changedSession = previous?.isAuthenticated == true &&
          !identical(previous?.session, next.session);
      if (changedSession || (previous?.isAuthenticated == true && !next.isAuthenticated)) {
        _acceptColdLocalTap = false;
        _pendingStartupRoute = null;
        _fcm.discardInitialMessage();
        final local = _notifications;
        if (local is FlutterLocalNotifikasi) unawaited(local.clear());
      }
      _fcm.setSession(next.isAuthenticated ? next.session : null);
      if (next.isAuthenticated) {
        final route = _pendingStartupRoute;
        _pendingStartupRoute = null;
        if (route != null) _onNotificationRoute(route);
      }
    }, fireImmediately: true);
    _lifecycle = AppLifecycleListener(onResume: _resumeNotifications);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initLocalNotifications());
    });
  }

  Future<void> _initLocalNotifications() async {
    try {
      await _notifications.init();
    } catch (_) {
      debugPrint('Notifikasi lokal belum siap.');
    }
  }

  void _resumeNotifications() {
    unawaited(_initLocalNotifications());
    unawaited(_fcm.retry());
    if (ref.read(authControllerProvider).isAuthenticated) {
      unawaited(ref.read(notificationCenterProvider).refresh());
    }
  }

  void _onNotificationRoute(String route) {
    if (!mounted || !route.startsWith('/') || route.startsWith('//')) return;
    final auth = ref.read(authControllerProvider);
    final id = notificationId(route);
    final session = auth.session;
    if (!auth.isAuthenticated || session == null) {
      // Retain only the untrusted key across startup/login, never logout.
      if (_acceptColdLocalTap && id != null) _pendingStartupRoute = '/notifications/$id';
      return;
    }
    // Let the router observe the auth change and mount before opening the tap.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !identical(ref.read(authControllerProvider).session, session)) return;
      await openNotification(ref, ref.read(routerProvider), id);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _notifications.setRouteHandler(null);
    _fcm.setRouteHandler(null);
    _fcm.allowForeground = null;
    _fcm.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: ApiConfig.staging ? 'PKG STAGING' : 'PKG Panunggangan',
      builder: ApiConfig.staging
          ? (context, child) => Column(children: [
              const ColoredBox(
                color: Colors.deepOrange,
                child: SafeArea(bottom: false, child: Center(child: Text(
                  'STAGING • Hanya akun uji',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ))),
              ),
              Expanded(child: child!),
            ])
          : null,
      themeMode: themeMode,
      debugShowCheckedModeBanner: false,
      theme: PkgTheme.light(),
      darkTheme: PkgTheme.dark(),
      locale: const Locale('id'),
      supportedLocales: const [Locale('id'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      scaffoldMessengerKey: notificationMessengerKey,
      routerConfig: router,
    );
  }
}
