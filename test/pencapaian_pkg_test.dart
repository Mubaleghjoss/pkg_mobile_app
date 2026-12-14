import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/app/navigation/notification_focus.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/pencapaian_pkg/pencapaian_pkg.dart';
import 'package:pkgenerus_app/features/pencapaian_pkg/pencapaian_pkg_screen.dart';
import 'package:pkgenerus_app/features/pencapaian_pkg/perjalanan_pkg_card.dart';
import 'package:pkgenerus_app/features/tugas/data/tugas_pkg.dart';
import 'package:pkgenerus_app/features/tugas/presentation/tugas_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _siswa = AuthSession(token: 'siswa', expiresAt: null, username: 'siswa',
    role: 'siswa', permissions: [], actor: AuthActor.siswa, userId: 1);
const _ortu = AuthSession(token: 'ortu', expiresAt: null, username: 'ortu',
    role: 'ortu', permissions: [], actor: AuthActor.ortu, userId: 2);

class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated, session: _siswa);

  void use(AuthSession session) {
    state = AuthState(status: AuthStatus.authenticated, session: session);
  }
}

Map<String, dynamic> _payload(
  int id, {
  bool malformed = false,
  bool fullCatalogue = false,
  int mappedTasks = 2,
  int verified = 3,
  int pending = 1,
}) => {
  'success': true,
  'data': <String, dynamic>{
    'siswa_id': id,
    'presensi': {
      'label': 'Presensi tercatat sepanjang waktu',
      'cakupan': 'seluruh_catatan_presensi',
      if (!malformed) 'total_tercatat': id + (fullCatalogue ? 6 : 2),
      'total_terverifikasi': 1,
      'status_tercatat': {
        for (final key in attendanceStatuses.keys)
          key: switch (key) {
            'hadir' => id + 1,
            'terlambat' when fullCatalogue => 2,
            'izin' when fullCatalogue => 1,
            'alpha' when fullCatalogue => 1,
            'lainnya' => 1,
            _ => 0,
          },
      },
      'status_terverifikasi': {
        for (final key in attendanceStatuses.keys) key: key == 'hadir' ? 1 : 0,
      },
    },
    'karakter_luhur': {
      'total_karakter': fullCatalogue ? 29 : 2,
      'karakter_terpetakan': mappedTasks > 0 ? 1 : 0,
      'karakter_dengan_pengajuan_terverifikasi': verified > 0 ? 1 : 0,
      'items': [
        {'id': 123, 'nomor': 2, 'slug': 'jujur', 'nama': 'Jujur', 'kategori': null,
          'tugas_terpetakan': mappedTasks, 'pengajuan_terverifikasi': verified,
          'pengajuan_menunggu_verifikasi': pending},
        {'id': 456, 'nomor': 5, 'slug': 'adil', 'nama': 'Adil', 'kategori': 'Sikap',
          'tugas_terpetakan': 0, 'pengajuan_terverifikasi': 0,
          'pengajuan_menunggu_verifikasi': 0},
        if (fullCatalogue)
          for (var i = 0; i < 27; i++)
            {'id': 1000 + i, 'nomor': i + 6, 'nama': 'Karakter $i',
              'tugas_terpetakan': 0, 'pengajuan_terverifikasi': 0,
              'pengajuan_menunggu_verifikasi': 0},
      ],
    },
  },
};

void main() {
  for (final id in [456, 5]) {
    testWidgets('achievement highlights ID only, not nomor ($id)', (tester) async {
      final store = MemorySessionStore();
      await store.write(_siswa);
      final dio = ApiClientFactory(sessionStore: store).dio;
      addTearDown(dio.close);
      final calls = <RequestOptions>[];
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        calls.add(options);
        handler.resolve(Response<dynamic>(requestOptions: options, statusCode: 200, data: _payload(1)));
      }));
      await tester.pumpWidget(ProviderScope(overrides: [
        sessionStoreProvider.overrideWithValue(store),
        dioProvider.overrideWithValue(dio),
        authControllerProvider.overrideWith(_Auth.new),
      ], child: MaterialApp(home: NotificationFocus.wrap(
        Uri.parse('/pencapaian/pkg?focus=achievement&focusId=$id'),
        const AuthState(status: AuthStatus.authenticated, session: _siswa),
        const PencapaianPkgScreen(),
      ))));
      await tester.pumpAndSettle();
      expect(calls.single.path, '/pencapaian-pkg');
      expect(calls.single.method, 'GET');
      if (id == 456) {
        expect(find.text('5. Adil'), findsOneWidget);
        expect(tester.getTopLeft(find.text('5. Adil')).dy,
            lessThan(tester.getTopLeft(find.text('1/2 karakter')).dy));
      } else {
        expect(find.text('Karakter ini tidak tersedia.'), findsOneWidget);
      }
      expect(find.text('Kembali ke notifikasi'), findsOneWidget);
    });
  }

  testWidgets('memisahkan sesi, gunakan token anak dari ortu tanpa selector, dan retry', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = MemorySessionStore();
    await store.write(_siswa);
    final dio = ApiClientFactory(sessionStore: store).dio;
    addTearDown(dio.close);
    final auth = _Auth();
    final delayed = Completer<void>();
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      requests.add(options);
      final isStudent = options.headers['Authorization'] == 'Bearer siswa';
      if (isStudent) await delayed.future;
      final fail = !isStudent && requests.length == 2;
      handler.resolve(Response<dynamic>(requestOptions: options,
        statusCode: fail ? 403 : 200,
        data: fail ? {'message': 'Akses ditolak'} : _payload(isStudent ? 1 : 2),
      ));
    }));
    await tester.pumpWidget(ProviderScope(overrides: [
      sessionStoreProvider.overrideWithValue(store),
      dioProvider.overrideWithValue(dio),
      authControllerProvider.overrideWith(() => auth),
    ], child: const MaterialApp(home: PencapaianPkgScreen())));
    for (var i = 0; i < 10 && requests.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(requests, hasLength(1));

    await store.write(_ortu);
    auth.use(_ortu);
    await tester.pumpAndSettle();
    expect(find.text('Pencapaian PKG anak'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('4 tercatat · 1 terverifikasi'), findsOneWidget);
    expect(find.text('Lainnya: 1 tercatat · 0 terverifikasi'), findsOneWidget);
    expect(find.textContaining('bukan khusus kegiatan PKG'), findsOneWidget);
    expect(find.text('2 karakter tersedia'), findsOneWidget);
    final list = find.byType(Scrollable);
    await tester.scrollUntilVisible(find.text('5. Adil'), 260, scrollable: list);
    expect(find.textContaining('Belum ada tugas terpetakan'), findsOneWidget);
    expect(find.textContaining('1 pengajuan menunggu verifikasi'), findsOneWidget);
    delayed.complete();
    await tester.pumpAndSettle();
    expect(find.text('Pencapaian PKG anak'), findsOneWidget);
    expect(find.text('Coba lagi'), findsNothing);
    expect(requests.map((r) => r.path).toSet(), {'/pencapaian-pkg'});
    expect(requests.every((r) => r.queryParameters.isEmpty), isTrue);
    expect(requests.map((r) => r.headers['Authorization']), ['Bearer siswa', 'Bearer ortu', 'Bearer ortu']);
    expect(requests.every((r) => r.headers['Accept'] == 'application/json'), isTrue);
  });

  testWidgets('Tugas berbagi rekap per sesi, dengan retry dan tarik untuk menyegarkan', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final store = MemorySessionStore();
    await store.write(_siswa);
    final dio = ApiClientFactory(sessionStore: store).dio;
    addTearDown(dio.close);
    final auth = _Auth();
    final ready = Completer<void>();
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      requests.add(options);
      final attempt = requests.length;
      if (attempt == 1) await ready.future;
      final isStudent = options.headers['Authorization'] == 'Bearer siswa';
      handler.resolve(Response<dynamic>(requestOptions: options,
        statusCode: attempt == 1 ? 503 : 200,
        data: attempt == 1
            ? {'message': 'Rekap tidak tersedia'}
            : _payload(isStudent ? 1 : 2, fullCatalogue: isStudent),
      ));
    }));
    final router = GoRouter(initialLocation: '/tugas', routes: [
      GoRoute(path: '/tugas', builder: (_, _) => const Scaffold(body: TugasScreen())),
      GoRoute(path: '/pencapaian/pkg', builder: (_, _) => const PencapaianPkgScreen()),
    ]);
    addTearDown(router.dispose);
    var dailyLoads = 0;
    await tester.pumpWidget(ProviderScope(overrides: [
      sessionStoreProvider.overrideWithValue(store),
      dioProvider.overrideWithValue(dio),
      authControllerProvider.overrideWith(() => auth),
      tugasHarianProvider.overrideWith((ref) async {
        dailyLoads++;
        return const TugasHarian(items: [], meta: TugasHarianMeta(date: 'hari ini'));
      }),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Perjalanan PKG'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is LinearProgressIndicator &&
        widget.semanticsLabel == 'Memuat perjalanan PKG'), findsOneWidget);
    expect(find.text('Komposisi kehadiran'), findsNothing);
    expect(find.text('Tidak ada tugas untuk tanggal ini.'), findsOneWidget);
    ready.complete();
    await tester.pumpAndSettle();
    expect(find.text('Rekap tidak tersedia'), findsOneWidget);
    expect(find.text('Karakter dengan pengajuan terverifikasi'), findsNothing);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('Hadir: 2'), findsOneWidget);
    expect(find.text('Terlambat: 2'), findsOneWidget);
    expect(find.text('1/29 karakter'), findsOneWidget);
    expect(find.textContaining('bukan khusus kegiatan PKG'), findsOneWidget);
    expect(find.text('Ada pengajuan menunggu verifikasi. Cek statusnya di rekap.'), findsOneWidget);
    expect(find.text('Pencapaian'), findsOneWidget);
    expect(find.text('Streak harian'), findsNothing);

    await tester.tap(find.text('Lihat rekap'));
    await tester.pumpAndSettle();
    expect(find.text('Pencapaian PKG'), findsOneWidget);
    expect(find.text('7 tercatat · 1 terverifikasi'), findsOneWidget);
    expect(requests, hasLength(2));
    router.pop();
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    expect(dailyLoads, 2);

    await store.write(_ortu);
    auth.use(_ortu);
    await tester.pumpAndSettle();
    expect(find.text('Hadir: 3'), findsOneWidget);
    expect(find.text('Hadir: 2'), findsNothing);
    expect(find.text('Terlambat: 0'), findsOneWidget);
    expect(find.text('1/2 karakter'), findsOneWidget);
    expect(find.text('Streak anak'), findsNothing);
    expect(requests.map((r) => r.path).toSet(), {'/pencapaian-pkg'});
    expect(requests.every((r) => r.queryParameters.isEmpty), isTrue);
    expect(requests.map((r) => r.headers['Authorization']),
        ['Bearer siswa', 'Bearer siswa', 'Bearer siswa', 'Bearer ortu']);
  });

  testWidgets('bar uses only recorded Hadir and Terlambat, and donut uses catalog total', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pumpCard(tester, _payload(5, fullCatalogue: true));

    final bar = find.byKey(const ValueKey('attendance-composition-bar'));
    final segments = find.descendant(of: bar, matching: find.byType(Expanded));
    expect(segments, findsNWidgets(2));
    final barWidth = tester.getSize(bar).width;
    expect(tester.getSize(segments.at(0)).width, closeTo(barWidth * 0.75, 0.01));
    expect(tester.getSize(segments.at(1)).width, closeTo(barWidth * 0.25, 0.01));
    expect(find.text('Hadir: 6'), findsOneWidget);
    expect(find.text('Terlambat: 2'), findsOneWidget);
    expect(find.text('1/29 karakter'), findsOneWidget);
    expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value,
        closeTo(1 / 29, 0.0001));
    final attendance = tester.getSemantics(
      find.bySemanticsLabel(
        'Komposisi kehadiran. Dari semua presensi, bukan khusus kegiatan PKG.',
      ),
    );
    final characters = tester.getSemantics(
      find.bySemanticsLabel('Karakter dengan pengajuan terverifikasi'),
    );
    expect(attendance.value, 'Hadir: 6. Terlambat: 2.');
    expect(characters.value, '1 dari 29 karakter.');
    semantics.dispose();
  });

  testWidgets('zero data is safe and card scrolls on a narrow phone with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final payload = _payload(1, mappedTasks: 0, verified: 0, pending: 0);
    final data = payload['data'] as Map<String, dynamic>;
    final attendance = data['presensi'] as Map<String, dynamic>;
    attendance['total_tercatat'] = 1;
    attendance['total_terverifikasi'] = 0;
    attendance['status_tercatat'] = {
      for (final status in attendanceStatuses.keys)
        status: status == 'lainnya' ? 1 : 0,
    };
    attendance['status_terverifikasi'] = {
      for (final status in attendanceStatuses.keys) status: 0,
    };
    final characters = data['karakter_luhur'] as Map<String, dynamic>;
    characters['total_karakter'] = 0;
    characters['items'] = [];
    await _pumpCard(tester, payload, textScale: 2);

    final bar = find.byKey(const ValueKey('attendance-composition-bar'));
    expect(bar, findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(Expanded)), findsNothing);
    expect(find.text('Hadir: 0'), findsOneWidget);
    expect(find.text('Terlambat: 0'), findsOneWidget);
    expect(find.textContaining('Belum ada catatan hadir atau terlambat.'), findsOneWidget);
    expect(find.text('0/0 karakter'), findsNothing);
    expect(find.text('Katalog karakter belum tersedia.'), findsOneWidget);
    expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, 0);
    await tester.ensureVisible(find.text('Lihat rekap'));
    await tester.pumpAndSettle();
    expect(find.text('Lihat rekap').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  const cardCases = [
    (
      tasks: 0,
      verified: 0,
      message: 'Belum ada tugas terpetakan ke karakter. Lihat katalog di rekap.',
    ),
    (
      tasks: 2,
      verified: 0,
      message: 'Belum ada pengajuan terverifikasi. Cek pemetaan karakter di rekap.',
    ),
    (
      tasks: 2,
      verified: 3,
      message: 'Lihat karakter yang sudah memiliki pengajuan terverifikasi di rekap.',
    ),
  ];
  for (final cardCase in cardCases) {
    testWidgets(cardCase.message, (tester) async {
      final payload = _payload(
        1,
        mappedTasks: cardCase.tasks,
        verified: cardCase.verified,
        pending: 0,
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          pencapaianPkgProvider(_siswa).overrideWith((ref) async =>
              PencapaianPkg.fromJson(payload['data'] as Map<String, dynamic>)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: PerjalananPkgCard(session: _siswa)),
        ),
      ));
      await tester.pumpAndSettle();
      for (final otherCase in cardCases) {
        expect(find.text(otherCase.message),
            otherCase == cardCase ? findsOneWidget : findsNothing);
      }
      expect(find.textContaining('menunggu verifikasi'), findsNothing);
      expect(find.text('Lihat rekap'), findsOneWidget);
      expect(find.byType(TextButton), findsOneWidget);
    });
  }

  test('jumlah yang tidak dikirim tidak ditampilkan seolah nol', () {
    expect(() => PencapaianPkg.fromJson(_payload(1, malformed: true)['data'] as Map<String, dynamic>),
        throwsFormatException);
  });
}

Future<void> _pumpCard(
  WidgetTester tester,
  Map<String, dynamic> payload, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      pencapaianPkgProvider(_siswa).overrideWith((ref) async =>
          PencapaianPkg.fromJson(payload['data'] as Map<String, dynamic>)),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: const SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: PerjalananPkgCard(session: _siswa),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}
