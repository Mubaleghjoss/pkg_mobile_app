import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pkgenerus_app/app/navigation/notification_navigation.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/app/router.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/notifications/notification_center.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Tugas baru reuses the student shell from the root inbox', (
    tester,
  ) async {
    await initializeDateFormatting('id');
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'PK Generus', packageName: 'test', version: '1.0',
      buildNumber: '1', buildSignature: '',
    );
    final dio = Dio()..interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {'success': true, 'data': <dynamic>[]},
      )),
    ));
    addTearDown(dio.close);
    final api = _DetailApi();
    final center = NotificationCenter(api)..rows = [
      Notice({
        'id': 1, 'title': 'Tugas baru', 'category': 'task', 'body': 'PKG',
        'route': '/tasks', 'created_at': '2026-01-01', 'read_at': '2026-01-02',
      }),
    ];
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(_StudentAuth.new),
      dioProvider.overrideWithValue(dio),
      notificationApiProvider.overrideWithValue(null),
      notificationCenterProvider.overrideWith((_) => center),
    ]);
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ));
    Future<void> transition() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }
    await transition();
    expect(router.state.uri.path, '/tugas');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Notifikasi'));
      await transition();
      expect(router.state.uri.path, '/notifications');
      await tester.tap(find.text('Tugas baru'));
      await transition();
      expect(tester.takeException(), isNull);
      expect(router.state.uri.path, '/tugas');
      expect(router.canPop(), isFalse);
      expect(router.state.uri.queryParameters['focusId'], '400');
      expect(api.calls, i + 1);
      expect(find.byType(HomeShell, skipOffstage: false), findsOneWidget);
    }

    // A verified push can arrive above the inbox or a standalone detail.
    openNotificationTarget(router, '/notifications');
    await transition();
    for (var i = 0; i < 2; i++) {
      openNotificationTarget(router, '/announcements/42');
      await transition();
      expect(router.state.uri.path, '/announcements/42');
    }
    await tester.binding.handlePopRoute();
    await transition();
    expect(router.state.uri.path, '/notifications');

    for (final id in [7, 7, 8]) {
      openNotificationTarget(router, '/chat?thread=pamong%3A$id');
      await transition();
      expect(router.state.uri.queryParameters['thread'], 'pamong:$id');
      expect(router.canPop(), isFalse);
    }
    await tester.binding.handlePopRoute();
    await transition();
    expect(router.state.uri.path, '/tugas');
    expect(tester.takeException(), isNull);
  });
}

class _DetailApi extends Fake implements NotificationApi {
  int calls = 0;

  @override
  Future<bool> current() async => true;

  @override
  Future<Map> request(String suffix, {String method = 'GET', Map<String, dynamic>? query, Map? data}) async {
    expect(suffix, '/1');
    expect(method, 'GET');
    calls++;
    return {'data': {
      'id': 1, 'title': 'Tugas baru', 'category': 'task', 'body': 'PKG',
      'route': '/chat', 'created_at': '2026-01-01', 'read_at': '2026-01-02',
      'target': {'type': 'task', 'id': 400},
    }};
  }
}

class _StudentAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
    status: AuthStatus.authenticated,
    session: AuthSession(
      token: 'student-test', expiresAt: null, username: 'siswa',
      actor: AuthActor.siswa, role: 'siswa', permissions: [],
    ),
  );
}
