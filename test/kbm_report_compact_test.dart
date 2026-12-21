import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kbm/kbm_screen.dart';

class _Parent extends AuthController {
  _Parent(this.session);
  final AuthSession session;

  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: session);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Parent report reflows and distinguishes zero from missing • $brightness', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final user = AuthSession(token: 'test', expiresAt: null, username: 'parent', role: 'ortu',
          actor: AuthActor.parse('ortu'), permissions: const [], mustChangePassword: false);
      final store = MemorySessionStore();
      await store.write(user);
      final dio = ApiClientFactory(sessionStore: store).dio;
      final requests = <RequestOptions>[];
      dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request);
        final empty = request.queryParameters['period'] == 'year';
        final metrics = <String, dynamic>{
          'possible': empty ? 0 : 4, 'assessed': 0, 'coverage': empty ? null : 0,
          'planned_grade_minutes': 120, 'reported_grade_minutes': 0,
          'remedial': 0, 'rotation': 0, 'murojaah': 0, 'overdue': 0,
        };
        handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
          'role': 'ortu', 'data': request.path == '/kbm/reminders' ? [] : <String, dynamic>{
            'from': '2027-01-01', 'to': '2027-01-31', 'as_of': '2027-01-07',
            'metrics': metrics, 'unmapped': 0,
            'students': [<String, dynamic>{...metrics, 'name': 'Anak dengan nama panjang',
              'grade': 'smp_7', 'student': 'a' * 64}],
            'duties': [<String, dynamic>{'name': 'Rahasia', 'hours': 3}],
          },
        }));
      }));
      await tester.pumpWidget(ProviderScope(overrides: [
        authControllerProvider.overrideWith(() => _Parent(user)),
        sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
      ], child: MaterialApp(theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(1.6)), child: child!), home: const ParentKbmReport())));
      await tester.pumpAndSettle();
      final bar = find.byWidgetPredicate((w) => w is LinearProgressIndicator &&
          w.semanticsLabel == 'Cakupan penilaian • Periode terpilih');
      final report = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(bar, 120, scrollable: report);
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0);
      expect(tester.widget<LinearProgressIndicator>(bar).semanticsValue, '0%');
      expect(find.textContaining('Cakupan: 0% (0/4)'), findsWidgets);
      await tester.scrollUntilVisible(find.text('Belum ada kompetensi dari sesi selesai.'), 120, scrollable: report);
      expect(find.textContaining('Penugasan'), findsNothing);
      expect(find.textContaining('Rahasia'), findsNothing);
      await tester.scrollUntilVisible(find.text('Tahun'), -120, scrollable: report);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tahun'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['period'], 'year');
      await tester.scrollUntilVisible(find.textContaining('Cakupan: — (0/0)'), 120, scrollable: report);
      expect(bar, findsNothing);
      expect(requests.every((r) => r.method == 'GET' && !r.queryParameters.containsKey('student')), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
