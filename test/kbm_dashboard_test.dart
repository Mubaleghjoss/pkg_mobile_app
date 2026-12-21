import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kbm/kbm_api.dart';
import 'package:pkgenerus_app/features/kbm/kbm_screen.dart';

class _DashboardAuth extends AuthController {
  _DashboardAuth(this.user);
  final AuthSession user;
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: user);
}

Future<void> _mount(WidgetTester tester, {bool narrow = false}) async {
  if (narrow) {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  final user = AuthSession(token: 'test', expiresAt: null, username: 'user', role: 'teacher',
      actor: AuthActor.parse('teacher'), permissions: const []);
  final store = MemorySessionStore();
  await store.write(user);
  final dio = ApiClientFactory(sessionStore: store).dio;
  dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
    final all = request.queryParameters['window'] == 'all';
    final data = request.path == '/kbm/reminders' ? [
      for (final timing in ['today', if (all) 'upcoming', 'late']) <String, dynamic>{
        'timing': timing, 'overdue': timing == 'late', 'student': 'a' * 64, 'target': 'b' * 64,
        'contacted': false, 'title': 'Latihan $timing', 'grade': 'smp_7', 'name': 'Ana', 'due': '2027-01-03',
      },
    ] : [
      for (var i = 1; i <= 3; i++) <String, dynamic>{
        'date': '${request.queryParameters['month']}-0${i == 3 ? 2 : 1}', 'id': 'lesson-$i',
        'rombel': i == 3 ? 'sma' : 'smp', 'teacher': 'Guru $i', 'start_time': '18:00',
        'end_time': '19:00', 'journal': i == 1 ? {'observation': 'OK'} : null, 'can_submit': true,
      },
    ];
    handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'role': 'teacher', 'data': data}));
  }));
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith(() => _DashboardAuth(user)),
    sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
  ], child: MaterialApp(theme: narrow ? ThemeData.dark() : ThemeData.light(),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(narrow ? 1.6 : 1)), child: child!), home: const KbmScreen())));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets('Date and class scope journal counts; shared mode hides them, narrow=$narrow', (tester) async {
      await _mount(tester, narrow: narrow);
      await _tap(tester, find.textContaining('Kalender '));
      final first = find.byKey(const ValueKey('kbm-day-1'));
      expect(tester.widget<Semantics>(first).properties.label, contains('2 sesi'));
      await _tap(tester, first);
      // Collapsing the calendar can leave the summary above the lazy viewport.
      Future<void> reveal(Finder target, double delta) async {
        await tester.scrollUntilVisible(target, delta,
            scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)));
        await tester.pumpAndSettle();
      }
      await reveal(find.text('Jurnal tersimpan • 1/2'), -120);
      expect(find.text('Jurnal tersimpan • 1/2'), findsOneWidget);
      expect(find.textContaining('Guru 3'), findsNothing);
      await _tap(tester, find.text('Semua tanggal'));
      expect(find.text('Jurnal tersimpan • 1/3'), findsOneWidget);
      await reveal(find.text('SMA'), -120);
      await _tap(tester, find.text('SMA'));
      expect(find.text('Jurnal tersimpan • 0/1'), findsOneWidget);
      await reveal(find.text('Semua jadwal'), -120);
      await _tap(tester, find.text('Semua jadwal'));
      await reveal(find.textContaining(RegExp(r'^Kalender (?!terbit)')), 120);
      expect(find.textContaining('Jurnal tersimpan'), findsNothing);
      expect(find.textContaining('jurnal bisa diisi'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Only requested reminder windows contribute counts, suggestions are not tasks', (tester) async {
    await _mount(tester);
    expect(find.textContaining('mendatang'), findsNothing);
    await _tap(tester, find.textContaining('1 terlambat'));
    expect(find.text('2 pengingat • 0 tugas • 2 saran'), findsOneWidget);
    await _tap(tester, find.text('Prioritas Pamong'));
    await _tap(tester, find.text('Semua hingga H+7'));
    expect(find.textContaining('1 mendatang'), findsOneWidget);
    expect(find.text('3 pengingat • 0 tugas • 3 saran'), findsOneWidget);
  }, skip: !operationsEnabled);
}
