import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/app/navigation/notification_focus.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/tugas/presentation/task_focus.dart';
import 'package:pkgenerus_app/features/tugas/presentation/tugas_riwayat_screen.dart';
import 'package:pkgenerus_app/features/tugas/presentation/tugas_screen.dart';
import 'package:pkgenerus_app/features/verifikasi/presentation/verifikasi_screen.dart';

class _Auth extends AuthController {
  _Auth(this.initial);
  final AuthState initial;
  @override
  AuthState build() => initial;
}

Future<List<RequestOptions>> _open(WidgetTester tester, AuthActor actor,
    String path, String type, Widget screen, {bool denied = false, bool verified = false}) async {
  final session = AuthSession(token: 'test', expiresAt: null, username: 'user',
      role: actor == AuthActor.staff ? 'teacher' : actor.name, permissions: [], actor: actor);
  final auth = AuthState(status: AuthStatus.authenticated, session: session);
  final store = MemorySessionStore();
  await store.write(session);
  final dio = ApiClientFactory(sessionStore: store).dio;
  addTearDown(dio.close);
  final calls = <RequestOptions>[];
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    calls.add(options);
    final page = options.queryParameters['page'] ?? 1;
    handler.resolve(Response<dynamic>(
      requestOptions: options,
      statusCode: denied ? 403 : 200,
      data: denied ? {'message': 'Ditolak'} : {
        'success': true,
        'meta': {'current_page': page, 'last_page': 2, 'total': 2},
        'data': type == 'task' ? [
          {'id': 7, 'nama': 'Salah', 'checklist': {'id': 42}},
          {'id': 42, 'nama': 'Tugas tujuan'},
        ] : [
          {'id': page == 1 ? 7 : 42, 'karakter_id': page == 1 ? 42 : 7,
           'karakter_nama': page == 1 ? 'Salah' : 'Tugas tujuan',
           'is_verified': verified, 'verification_reversed': !verified,
           'siswa_nama': 'Siswa uji', 'hasil_teks': 'Isi jawaban'},
        ],
      },
    ));
  }));
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith(() => _Auth(auth)),
    sessionStoreProvider.overrideWithValue(store), dioProvider.overrideWithValue(dio),
  ], child: MaterialApp(theme: ThemeData.dark(), home: Scaffold(body:
      NotificationFocus.wrap(Uri.parse('$path?focus=$type&focusId=42'), auth, screen)))));
  await tester.pumpAndSettle();
  expect(calls, isNotEmpty);
  expect(calls.every((r) => r.method == 'GET' && r.headers['Authorization'] == 'Bearer test'), isTrue);
  expect(find.text('Salah'), findsNothing);
  return calls;
}

void main() {
  testWidgets('daily task matches task ID, not checklist; never submits', (tester) async {
    final calls = await _open(tester, AuthActor.siswa, '/tugas', 'task', const TugasScreen());
    expect(calls.single.path, '/tugas-pkg');
    expect(find.text('Tugas tujuan'), findsOneWidget);
    expect(find.text('Tandai selesai'), findsOneWidget);
  });

  testWidgets('narrow dark task detail accommodates enlarged text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, AuthActor.siswa, '/tugas', 'task', const TugasScreen());
    await tester.scrollUntilVisible(find.text('Kembali ke notifikasi'), 150);
    expect(tester.takeException(), isNull);
  });

  testWidgets('parent cannot submit even when daily read_only is absent', (tester) async {
    await _open(tester, AuthActor.ortu, '/tugas', 'task', const TugasScreen());
    expect(find.text('Tugas tujuan'), findsOneWidget);
    expect(find.text('Tandai selesai'), findsNothing);
  });

  testWidgets('review page two only, no bulk preselection or automatic verification', (tester) async {
    final calls = await _open(tester, AuthActor.staff, '/verifikasi', 'submission', const VerifikasiScreen());
    expect(calls.map((r) => r.queryParameters['page']), [1, 2]);
    expect(calls.every((r) => r.path == '/pamong/verifikasi' && r.queryParameters['status'] == 'unverified'), isTrue);
    expect(find.text('Tugas tujuan'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Verifikasi'), findsOneWidget);
  });

  testWidgets('already handled review cannot be approved again', (tester) async {
    await _open(tester, AuthActor.staff, '/verifikasi', 'submission', const VerifikasiScreen(), verified: true);
    expect(find.text('Tugas tujuan'), findsNothing);
    expect(find.text('Kembali ke notifikasi'), findsOneWidget);
  });

  for (final role in [AuthActor.ortu, AuthActor.siswa]) {
    testWidgets('history $role uses checklist ID and shows reversal', (tester) async {
      final calls = await _open(tester, role, '/tugas/riwayat',
        role == AuthActor.ortu ? 'submission' : 'verification', const TugasRiwayatScreen());
      expect(calls.map((r) => r.queryParameters['page']), [1, 2]);
      expect(calls.every((r) => r.path == '/tugas-pkg/history'), isTrue);
      expect(find.textContaining('Verifikasi dibatalkan'), findsOneWidget);
      expect(find.text('Isi jawaban'), findsOneWidget);
    });
  }

  testWidgets('denied history stops and exposes return', (tester) async {
    final calls = await _open(tester, AuthActor.siswa, '/tugas/riwayat', 'verification', const TugasRiwayatScreen(), denied: true);
    expect(calls, hasLength(1));
    expect(find.text('Kembali ke notifikasi'), findsOneWidget);
  });

  test('stop on repeated rows or changed session before accepting a match', () async {
    for (final changed in [true, false]) {
      var current = true;
      var loads = 0;
      final result = await findChecklist<int>(id: 42, rowId: (n) => n,
        current: () async => current,
        load: (page) async {
          loads++;
          if (changed) current = false;
          return Paginated(items: [changed ? 42 : 1], meta: PageMeta(
            currentPage: page, lastPage: 100, perPage: 1, total: 100));
        });
      expect(result, isNull);
      expect(loads, changed ? 1 : 2);
    }
  });
}
