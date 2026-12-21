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

class _Auth extends AuthController {
  _Auth(this.user);
  final AuthSession user;
  @override
  AuthState build() => AuthState(status: AuthStatus.authenticated, session: user);
}

AuthSession _account(String role) => AuthSession(token: 'test', expiresAt: null,
    username: 'test', role: role, actor: AuthActor.parse(role), permissions: const []);

void main() {
  const id = '12345678-1234-1234-1234-123456789012';
  late MemorySessionStore store;
  late Dio dio;
  late List<RequestOptions> sent;
  late AuthSession admin;
  late bool legacy;

  Future<void> prepare() async {
    legacy = false;
    sent = [];
    store = MemorySessionStore();
    admin = _account('admin');
    await store.write(admin);
    dio = ApiClientFactory(sessionStore: store).dio;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, handler) {
      sent.add(o);
      final page = o.queryParameters['page'];
      final data = switch (o.path) {
        '/kbm/drafts' => <String, dynamic>{
          'page': page, 'more': page == 1,
          'records': <Json>[{'id': id, 'semester': page, 'start_time': '19:30',
            'created_at': '2026-12-01 12:00:00', 'private': 'hidden'}],
        },
        '/kbm/drafts/$id' => <String, dynamic>{
          'id': id, 'semester': 2, 'start_time': '19:30', 'excluded_dates': [],
          'minutes': {'quran': '30', 'hadits': '30', 'other': '30'},
          'status': 'draft', 'publishable': false, 'gaps': ['2027-01-01 smp: guru'],
          'sessions': <Json>[
            for (final group in ['smp', 'sma', 'smp_7']) {
              'date': '2027-01-01', 'semester': 2, 'rombel': group, 'targets': [],
              'start_time': '19:30', 'end_time': '21:00', 'slot': '2027-01-01@19:30@$group',
              'editable': group == 'smp', 'teacher': group == 'sma' ? 'Guru' : null,
            },
          ],
        },
        _ => <Json>[],
      };
      handler.resolve(Response(requestOptions: o,
        statusCode: legacy && o.path == '/kbm/drafts' ? 405 : 200,
        data: {'role': 'admin', 'data': data}));
    }));
  }

  test('list rejects other roles and stale sessions before network', () async {
    await prepare();
    final old = KbmApi(dio, store, admin);
    for (final role in ['guru', 'teacher', 'siswa', 'ortu']) {
      final user = _account(role);
      await store.write(user);
      await expectLater(KbmApi(dio, store, user).savedDrafts(1), throwsA(isA<KbmError>()));
    }
    await expectLater(old.savedDrafts(1), throwsA(isA<KbmError>()));
    expect(sent, isEmpty);
  });

  test('list sends only page and projects metadata', () async {
    await prepare();
    final api = KbmApi(dio, store, admin);
    final result = await api.savedDrafts(1);
    expect(result.records.single.containsKey('private'), isFalse);
    expect(sent.single.queryParameters, {'page': 1});
    expect(sent.single.data, isNull);
    expect(sent.single.method, 'GET');
  }, skip: !operationsEnabled);

  for (final fallback in [false, true]) {
    testWidgets('on-demand list and incomplete review, legacy=$fallback', (tester) async {
      // Construct Dio and its interceptor queues inside the widget test's fake clock.
      await prepare();
      legacy = fallback;
      await tester.pumpWidget(ProviderScope(overrides: [
        authControllerProvider.overrideWith(() => _Auth(admin)),
        sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
      ], child: const MaterialApp(home: KbmScreen())));
      await tester.pumpAndSettle();
      Future<void> tap(Finder item) async {
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }
      await tap(find.text('Rencanakan semester'));
      final button = find.text('Draf tersimpan saya');
      await tester.scrollUntilVisible(button, 180, scrollable: find.byType(Scrollable).first);
      expect(sent.any((o) => o.path.contains('drafts')), isFalse);
      await tap(button);
      if (fallback) {
        expect(find.textContaining('Daftar belum tersedia'), findsOneWidget);
        await tester.enterText(find.byType(TextField), id);
        await tap(find.text('Buka kembali draf'));
      } else {
        await tap(find.byTooltip('Halaman berikutnya'));
        expect(sent.last.queryParameters, {'page': 2});
        await tap(find.text('Semester 2 • 19:30 WIB'));
      }
      expect(sent.last.path, '/kbm/drafts/$id');
      await tap(find.text('Tinjau 2 sesi tanpa guru'));
      expect(find.text('Atur guru & target'), findsOneWidget);
      await tap(find.byTooltip('Sesi berikutnya'));
      expect(find.text('Jumat, 1 Januari • SMP 7'), findsOneWidget);
      expect(find.text('Sesi ini hanya dapat ditinjau.'), findsOneWidget);
      await tap(find.text('Semua sesi'));
      expect(find.text('3 sesi'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(sent.every((o) => o.method == 'GET'), isTrue);
    }, skip: !operationsEnabled);
  }
}
