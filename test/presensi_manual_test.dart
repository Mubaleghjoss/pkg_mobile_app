import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/presensi/application/presensi_access.dart';
import 'package:pkgenerus_app/features/presensi/data/presensi_repository.dart';
import 'package:pkgenerus_app/features/presensi/presentation/presensi_form_screen.dart';
import 'package:pkgenerus_app/features/presensi/presentation/presensi_screen.dart';

void main() {
  testWidgets('Scan QR clears the last action and count on a narrow phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final dio = Dio();
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith(() => _Auth(_auth(['manage_attendance']))),
      presensiRepositoryProvider.overrideWithValue(_Repo(dio)),
    ], child: MaterialApp(theme: ThemeData.dark(), home: Scaffold(
      appBar: AppBar(),
      body: const PresensiScreen(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {}, label: const Text('Scan QR'), icon: const Icon(Icons.qr_code_scanner),
      ),
      bottomNavigationBar: const SizedBox(height: 80),
    ))));
    await tester.pumpAndSettle();
    final fab = tester.getRect(find.byType(FloatingActionButton));
    expect(tester.getRect(find.text('Menampilkan 1 dari 1 baris')).bottom, lessThan(fab.top));
    expect(tester.getRect(find.byTooltip('Aksi')).bottom, lessThan(fab.top));
    await tester.tap(find.byTooltip('Aksi'));
    await tester.pumpAndSettle();
    expect(find.text('Verifikasi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('only server-computed staff grants permit manual create', () {
    expect(_auth(['manage_attendance']).canCreateManualAttendance, isFalse);
    expect(_auth(['*']).canCreateManualAttendance, isFalse);
    expect(_auth([manualAttendanceBinaan]).canCreateManualAttendance, isTrue);
    expect(_auth([manualAttendanceAllStudents]).canCreateManualAttendance, isTrue);
    expect(
      _auth([manualAttendanceAllStudents], actor: AuthActor.siswa)
          .canCreateManualAttendance,
      isFalse,
    );
    expect(_auth([manualAttendanceBinaan]).canReadAttendance, isFalse);
    expect(_auth(['manage_attendance']).canReadAttendance, isTrue);
  });

  testWidgets('legacy manage grant cannot open the manual form directly', (
    tester,
  ) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          () => _Auth(_auth(['manage_attendance'])),
        ),
      ],
      child: const MaterialApp(home: PresensiFormScreen()),
    ));
    await tester.pumpAndSettle();
    expect(
      find.text('Akun ini tidak memiliki izin untuk mencatat presensi manual.'),
      findsOneWidget,
    );
    expect(find.text('Simpan'), findsNothing);
  });

  testWidgets('contextual create pushes, saves once, then refreshes the list', (
    tester,
  ) async {
    final dio = Dio();
    addTearDown(dio.close);
    final repo = _Repo(dio);
    final router = GoRouter(
      initialLocation: '/presensi',
      routes: [
        GoRoute(
          path: '/presensi',
          builder: (_, _) => const Scaffold(body: PresensiScreen()),
        ),
        GoRoute(
          path: '/presensi/baru',
          builder: (_, _) => const PresensiFormScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          () => _Auth(_auth(['view_attendance', manualAttendanceBinaan])),
        ),
        presensiRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    expect(repo.listCalls, 1);
    expect(find.text('Statistik'), findsOneWidget);
    expect(find.text('Presensi Wajah'), findsOneWidget);

    await tester.tap(find.text('Catat Presensi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih siswa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ani'));
    await tester.pumpAndSettle();

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Simpan'),
    );
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    expect(repo.createCalls, 1);
    expect(repo.savedId, 42);
    expect(repo.listCalls, 1);

    repo.pending.complete(ApiResult.success(const Presensi(
      id: 1,
      tanggal: '2026-01-01',
      status: 'hadir',
      siswaNama: 'Ani',
    )));
    await tester.pumpAndSettle();
    expect(find.byType(PresensiFormScreen), findsNothing);
    expect(find.byType(PresensiScreen), findsOneWidget);
    expect(repo.listCalls, 2);
  });
}

AuthState _auth(List<String> permissions, {AuthActor actor = AuthActor.staff}) =>
    AuthState(
      status: AuthStatus.authenticated,
      session: AuthSession(
        token: 'test',
        expiresAt: null,
        username: 'tester',
        role: 'teacher',
        permissions: permissions,
        actor: actor,
      ),
    );

class _Auth extends AuthController {
  _Auth(this.initial);

  final AuthState initial;

  @override
  AuthState build() => initial;
}

class _Repo extends PresensiRepository {
  _Repo(super.dio);

  int listCalls = 0;
  int createCalls = 0;
  int? savedId;
  final pending = Completer<ApiResult<Presensi>>();
  static const _meta = PageMeta(
    currentPage: 1,
    lastPage: 1,
    perPage: 15,
    total: 1,
  );

  @override
  Future<ApiResult<Paginated<Presensi>>> list({
    int page = 1,
    String? tanggal,
    String? status,
    int? siswaId,
    bool? verified,
    int? perPage,
  }) async {
    listCalls++;
    return ApiResult.success(const Paginated(items: [
      Presensi(id: 12, tanggal: '2026-01-01', status: 'hadir', siswaNama: 'Budi'),
    ], meta: _meta));
  }

  @override
  Future<ApiResult<Paginated<ManualAttendanceStudent>>> manualStudents({
    int page = 1,
    String search = '',
  }) async => ApiResult.success(const Paginated(
    items: [(id: 42, nama: 'Ani', nis: '123')],
    meta: _meta,
  ));

  @override
  Future<ApiResult<Presensi>> create({
    required int siswaId,
    required DateTime tanggal,
    required StatusPresensi status,
    String? jamMasuk,
    String? jamKeluar,
    String? keterangan,
  }) {
    createCalls++;
    savedId = siswaId;
    return pending.future;
  }
}
