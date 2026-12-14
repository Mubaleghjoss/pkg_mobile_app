import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../api_config.dart';
import '../network/api_client.dart';
import '../storage/session_store.dart';
import 'local_notifications.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (ApiConfig.staging) return;
  // Android displays the server's generic notification. Do not post a duplicate.
  await Firebase.initializeApp();
}

bool get _supportsFcm => !ApiConfig.staging && !ApiConfig.localQa && !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<void>? _firebaseInit;

/// Optional startup work: a Firebase configuration failure must not block auth.
Future<void> warmUpFirebaseMessaging() async {
  if (!_supportsFcm) return;
  try {
    await _initializeFirebaseMessaging();
  } catch (_) {
    debugPrint('FCM belum siap; akan dicoba kembali.');
  }
}

Future<void> _initializeFirebaseMessaging() => _firebaseInit ??=
    Future<void>.microtask(() async {
      if (ApiConfig.staging) return;
      try {
        await Firebase.initializeApp();
        FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      } catch (_) {
        _firebaseInit = null;
        rethrow;
      }
    });

abstract class PushMessaging {
  Future<void> initialize();
  Future<void> enable();
  Stream<RemoteMessage> get foregroundMessages;
  Stream<RemoteMessage> get openedMessages;
  Stream<String> get tokenRefreshes;
  Future<RemoteMessage?> getInitialMessage();
  Future<String?> getToken();
}

class _FirebasePushMessaging implements PushMessaging {
  const _FirebasePushMessaging();

  @override
  Future<void> initialize() => _initializeFirebaseMessaging();

  @override
  Future<void> enable() async {
    final messaging = FirebaseMessaging.instance;
    // Permission prompts belong to the user-initiated Profile flow.
    await messaging.setAutoInitEnabled(true);
  }

  @override
  Stream<RemoteMessage> get foregroundMessages => FirebaseMessaging.onMessage;
  @override
  Stream<RemoteMessage> get openedMessages => FirebaseMessaging.onMessageOpenedApp;
  @override
  Stream<String> get tokenRefreshes => FirebaseMessaging.instance.onTokenRefresh;
  @override
  Future<RemoteMessage?> getInitialMessage() =>
      FirebaseMessaging.instance.getInitialMessage();
  @override
  Future<String?> getToken() => FirebaseMessaging.instance.getToken();
}

class FcmPushService {
  FcmPushService({
    required Dio dio,
    required SessionStore sessionStore,
    required NotifikasiLokal notifications,
    PushMessaging? messaging,
  }) : _dio = dio,
       _sessionStore = sessionStore,
       _notifications = notifications,
       _messaging = messaging ?? const _FirebasePushMessaging(),
       _supported = messaging != null || _supportsFcm;

  static const _revocationTimeout = Duration(seconds: 2);

  final Dio _dio;
  final SessionStore _sessionStore;
  final NotifikasiLokal _notifications;
  final PushMessaging _messaging;
  final bool _supported;
  _PushSession? _active;
  bool _initialMessageRead = false;
  bool _disposed = false;
  void Function(String route)? _routeHandler;
  Future<bool> Function(int id)? allowForeground;

  void setRouteHandler(void Function(String route)? handler) {
    _routeHandler = handler;
  }

  /// Do not carry a previous user's cold-start tap through a fresh login.
  void discardInitialMessage() => _initialMessageRead = true;

  void setSession(AuthSession? session) {
    if (!_supported || _disposed || identical(session, _active?.session)) return;
    stop();
    if (session == null) return;
    _active = _PushSession(session);
    unawaited(retry());
  }

  bool _isActive(_PushSession active) =>
      identical(_active, active) && !active.requests.isCancelled;

  /// Single-flight setup; retry transient failures on the next app resume.
  Future<void> retry() {
    final active = _active;
    if (active == null || !_isActive(active)) return Future<void>.value();
    return active.initializing ??= _start(active).whenComplete(() {
      active.initializing = null;
    });
  }

  Future<void> _start(_PushSession active) async {
    try {
      final snapshot = await _sessionStore.readSnapshot();
      if (!_isActive(active) || snapshot == null ||
          (active.snapshot == null
              ? !identical(snapshot.session, active.session)
              : !active.snapshot!.isSameSession(snapshot))) {
        return;
      }
      active.snapshot ??= snapshot;
      await _messaging.initialize();
      if (!_isActive(active)) return;
      active.opened ??= _messaging.openedMessages.listen(
        (message) => unawaited(_onOpened(active, message)), onError: _streamError,
      );
      active.foreground ??= _messaging.foregroundMessages.listen(
        (message) => unawaited(_onMessage(active, message)), onError: _streamError,
      );
      if (!_initialMessageRead) {
        _initialMessageRead = true;
        try {
          final message = await _messaging.getInitialMessage();
          if (message != null) await _onOpened(active, message);
        } catch (_) {
          if (_isActive(active)) _initialMessageRead = false;
          debugPrint('FCM tidak dapat membaca notifikasi peluncuran.');
        }
      }
      if (!_isActive(active)) return;
      if (!active.enabled) {
        // Avoid competing with the local plugin's permission prompt.
        await _notifications.init();
        if (!_isActive(active)) return;
        await _messaging.enable();
        if (!_isActive(active)) return;
        active.enabled = true;
      }
      active.refresh ??= _messaging.tokenRefreshes.listen((token) {
        if (!_isActive(active) || token.isEmpty) return;
        active.refreshVersion++;
        _queueToken(active, token);
      }, onError: _streamError);
      final known = active.latestToken;
      if (known != null) {
        _queueToken(active, known);
        return;
      }
      final version = active.refreshVersion;
      final token = await _messaging.getToken();
      if (_isActive(active) && version == active.refreshVersion &&
          token != null && token.isNotEmpty) {
        _queueToken(active, token);
      }
    } catch (_) {
      if (_isActive(active)) debugPrint('FCM belum siap; dapat dicoba kembali.');
    }
  }

  void _queueToken(_PushSession active, String token) {
    active.latestToken = token;
    active.pendingToken = token;
    if (!active.registering) unawaited(_registerPending(active));
  }

  Future<void> _registerPending(_PushSession active) async {
    active.registering = true;
    try {
      while (_isActive(active) && active.pendingToken != null) {
        final token = active.pendingToken!;
        active.pendingToken = null;
        if (token == active.registeredToken) continue;
        try {
          if (!await _isCurrent(active) || !_isActive(active)) break;
          if (active.pendingToken != null && active.pendingToken != token) continue;
          final previous = active.registeredToken;
          if (previous != null && previous != token) {
            await _revokeToken(previous, active.snapshot!, active.requests);
            active.registeredToken = null;
            if (!_isActive(active)) break;
          }
          // A failed or canceled response does not prove the server skipped it.
          active.attemptedTokens.add(token);
          final response = await _dio.post<dynamic>(
            '/mobile/device-token',
            data: {
              'token': token,
              'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
              'app_version': '1.6.0',
            },
            options: ApiClientFactory.requireSession(active.snapshot!),
            cancelToken: active.requests,
          );
          final status = response.statusCode ?? 0;
          if (status >= 200 && status < 300) {
            active.registeredToken = token;
          } else if (_isActive(active)) {
            debugPrint('Registrasi FCM gagal (HTTP $status).');
          }
        } catch (_) {
          if (_isActive(active)) debugPrint('Registrasi FCM belum berhasil.');
        }
      }
    } finally {
      active.registering = false;
    }
  }

  Future<bool> _isCurrent(_PushSession active) async =>
      _isActive(active) &&
      (active.snapshot?.isSameSession(await _sessionStore.readSnapshot()) ?? false) &&
      _isActive(active);

  /// Best-effort cleanup before explicit logout, while the bearer is usable.
  Future<void> revokeCurrentToken(SessionSnapshot expected) async {
    final active = _active;
    if (active == null ||
        !(active.snapshot?.isSameSession(expected) ??
            identical(active.session, expected.session))) {
      return;
    }
    // Retain the paused session so resume and repeated auth notifications
    // cannot restart registration while logout is in progress.
    _pause(active);
    await (active.revocation ??= _revokeAttemptedTokens(active, expected));
  }

  Future<void> _revokeAttemptedTokens(
    _PushSession active,
    SessionSnapshot expected,
  ) async {
    if (active.attemptedTokens.isEmpty) return;
    try {
      // One wall-clock budget for the whole batch, including interceptors.
      await Future.wait<void>(
        active.attemptedTokens.map(
          (token) => _revokeToken(token, expected, active.revocationRequests),
        ),
      ).timeout(_revocationTimeout);
    } on TimeoutException {
      active.revocationRequests.cancel('Pencabutan registrasi FCM timeout.');
      debugPrint('Pencabutan registrasi FCM timeout.');
    }
  }

  Future<void> _revokeToken(
    String token,
    SessionSnapshot expected,
    CancelToken cancelToken,
  ) async {
    try {
      final response = await _dio.delete<dynamic>(
        '/mobile/device-token',
        data: {'token': token},
        options: ApiClientFactory.requireSession(expected),
        cancelToken: cancelToken,
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        debugPrint('Pencabutan registrasi FCM gagal (HTTP $status).');
      }
    } catch (_) {
      debugPrint('Pencabutan registrasi FCM belum berhasil.');
    }
  }

  Future<void> _onMessage(_PushSession active, RemoteMessage message) async {
    final id = _id(message);
    if (id == null || !active.seen.add(id)) return;
    if (active.seen.length > 256) active.seen.remove(active.seen.first);
    try {
      if (!await _isCurrent(active) || await allowForeground?.call(id) != true) return;
      await _notifications.init();
      if (!await _isCurrent(active)) return;
      await tampilkanDenganRute(
        notifikasi: _notifications,
        // Android action PendingIntent request codes use local id * 16.
        // Keep the full untrusted inbox key only in the tap payload.
        id: id & 0x0fffffff,
        tone: NotificationTone.forCategory(message.data['category']),
        judul: 'PKGenerus',
        isi: 'Ada aktivitas baru. Buka aplikasi untuk melihatnya.',
        route: '/notifications/$id',
      );
    } catch (_) {
      debugPrint('Notifikasi FCM tidak dapat ditampilkan.');
    }
  }

  Future<void> _onOpened(_PushSession active, RemoteMessage message) async {
    try {
      if (await _isCurrent(active)) _routeHandler?.call(_routeOf(message));
    } catch (_) {
      debugPrint('Rute notifikasi FCM tidak dapat dibuka.');
    }
  }

  int? _id(RemoteMessage message) {
    final raw = message.data['notification_id'];
    return raw is String && RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(raw) ? int.tryParse(raw) : null;
  }

  String _routeOf(RemoteMessage message) {
    final id = _id(message);
    if (id != null) return '/notifications/$id';
    // Preserve legacy hints for existing consumers; app only opens its inbox without an ID.
    return message.data['route'] == '/tugas' ? '/tugas' : '/notifications';
  }

  void stop() {
    final active = _active;
    _active = null;
    if (active == null) return;
    _pause(active);
    active.revocationRequests.cancel('Sesi notifikasi telah berubah.');
  }

  static void _pause(_PushSession active) {
    if (active.requests.isCancelled) return;
    active.requests.cancel('Registrasi notifikasi dihentikan.');
    for (final subscription in [active.opened, active.foreground, active.refresh]) {
      if (subscription != null) unawaited(_cancel(subscription));
    }
  }

  void dispose() {
    _disposed = true;
    _routeHandler = null;
    stop();
  }

  static void _streamError(Object _) => debugPrint('Aliran FCM mengalami galat.');

  static Future<void> _cancel(StreamSubscription<dynamic> subscription) async {
    try {
      await subscription.cancel();
    } catch (_) {
      debugPrint('Langganan FCM tidak dapat dilepas.');
    }
  }
}

class _PushSession {
  _PushSession(this.session);

  final AuthSession session;
  final requests = CancelToken();
  final revocationRequests = CancelToken();
  final attemptedTokens = <String>{};
  final seen = <int>{};
  SessionSnapshot? snapshot;
  Future<void>? initializing;
  StreamSubscription<RemoteMessage>? opened;
  StreamSubscription<RemoteMessage>? foreground;
  StreamSubscription<String>? refresh;
  bool enabled = false;
  int refreshVersion = 0;
  bool registering = false;
  String? latestToken;
  String? pendingToken;
  String? registeredToken;
  Future<void>? revocation;
}
