import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kelompok_binaan/application/kelompok_binaan_provider.dart';
import 'package:pkgenerus_app/features/kelompok_binaan/data/kelompok_binaan_repository.dart';
import 'package:pkgenerus_app/features/kelompok_binaan/presentation/kelompok_binaan_screen.dart';

class _Repo extends Mock implements KelompokBinaanRepository {}

class _Auth extends AuthController {
  _Auth(this.value);
  final AuthState value;
  @override
  AuthState build() => value;
}

AuthState _auth(String role, {AuthActor actor = AuthActor.staff, DateTime? expires}) => AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(token: 'test', expiresAt: expires, username: 'User', role: role, permissions: const ['*'], actor: actor),
);

KelompokBinaan _group({bool archived = false}) => KelompokBinaan.fromJson({
  'id': 1, 'nama': 'Tujuan Binaan', 'pamong': {'id': 12, 'name': 'Pamong Utama'},
  'archived_at': archived ? '2026-07-01T10:00:00Z' : null, 'anggota_count': 1,
});

final _student = SiswaBinaan.fromJson({
  'id': 34, 'nama': 'Siswa Uji', 'nis': '0034', 'school_grade': 'Kelas 8',
  'kelompok_binaan_id': 2, 'kelompok_binaan_nama': 'Asal Binaan',
});

ApiResult<Paginated<T>> _page<T>(List<T> items) => ApiResult.success(Paginated(items: items, meta: PageMeta(currentPage: 1, lastPage: 1, perPage: 20, total: items.length)));

Future<void> _mount(WidgetTester tester, _Repo repo, {AuthState? auth}) async {
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith(() => _Auth(auth ?? _auth('admin'))),
    kelompokBinaanRepositoryProvider.overrideWithValue(repo),
  ], child: const MaterialApp(home: KelompokBinaanScreen())));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

_Repo _withGroup() {
  final repo = _Repo();
  when(() => repo.groups(1, '', KelompokStatus.active)).thenAnswer((_) async => _page([_group()]));
  when(() => repo.anggota(1, 1, '')).thenAnswer((_) async => _page([_student]));
  return repo;
}

void main() {
  test('direct route requires a nonexpired staff admin regardless of permissions', () {
    const path = NavigationPolicy.kelompokBinaanPath;
    expect(NavigationPolicy(_auth('admin')).redirectAuthenticated(path), isNull);
    for (final state in [
      _auth('teacher'), _auth('guru'), _auth('pkg_manager'),
      _auth('admin', actor: AuthActor.siswa), _auth('admin', actor: AuthActor.ortu),
      _auth('admin', expires: DateTime(2000)), const AuthState.unknown(),
    ]) {
      final policy = NavigationPolicy(state);
      expect(policy.redirectAuthenticated(path), policy.home);
    }
  });

  testWidgets('non-admin screen never loads admin data', (tester) async {
    final repo = _Repo();
    await _mount(tester, repo, auth: _auth('teacher'));
    expect(find.textContaining('Hanya admin'), findsOneWidget);
    verifyZeroInteractions(repo);
  });

  testWidgets('cross-class search shows assignment and only moves after confirmation', (tester) async {
    final repo = _withGroup();
    when(() => repo.siswa(1, '')).thenAnswer((_) async => _page<SiswaBinaan>([]));
    when(() => repo.siswa(1, '0034')).thenAnswer((_) async => _page([_student]));
    when(() => repo.assign(1, 34, previousGroup: 2, targetPamong: 12)).thenAnswer((_) async => ApiResult.success(true));
    await _mount(tester, repo);
    await _tap(tester, find.text('Tujuan Binaan'));

    Future<void> pick() async {
      await _tap(tester, find.text('Tambah atau pindah siswa'));
      expect(find.text('Pilih siswa lintas kelas'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Cari nama atau NIS'), '0034');
      await _tap(tester, find.byTooltip('Cari').last);
      final dialog = find.byType(Dialog);
      expect(find.descendant(of: dialog, matching: find.textContaining('Saat ini: Asal Binaan')), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.textContaining('Kelas 8')), findsOneWidget);
      await _tap(tester, find.descendant(of: dialog, matching: find.text('Siswa Uji')));
      expect(find.textContaining('Tujuan: Tujuan Binaan'), findsOneWidget);
    }

    await pick();
    await _tap(tester, find.text('Batal'));
    verifyNever(() => repo.assign(1, 34, previousGroup: 2, targetPamong: 12));
    await pick();
    await _tap(tester, find.text('Pindahkan siswa'));
    verify(() => repo.assign(1, 34, previousGroup: 2, targetPamong: 12)).called(1);
  });

  testWidgets('create requires one active pamong and saves the selected ID', (tester) async {
    final repo = _withGroup();
    final pamong = PamongBinaan.fromJson({'id': 12, 'name': 'Pamong Pilihan'});
    when(() => repo.pamong(1, '')).thenAnswer((_) async => _page([pamong]));
    when(() => repo.save(nama: 'Kelompok Baru', pamongId: 12)).thenAnswer((_) async => ApiResult.success(_group()));
    await _mount(tester, repo);
    await _tap(tester, find.text('Buat kelompok'));
    await tester.enterText(find.byType(TextFormField), 'Kelompok Baru');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Simpan')).onPressed, isNull);
    await _tap(tester, find.text('Pilih pamong'));
    await _tap(tester, find.text('Pamong Pilihan'));
    expect(find.text('Pamong utama: Pamong Pilihan'), findsOneWidget);
    await _tap(tester, find.text('Simpan'));
    verify(() => repo.save(nama: 'Kelompok Baru', pamongId: 12)).called(1);
    expect(find.text('Kelompok dibuat.'), findsOneWidget);
  });

  testWidgets('removal and archive support cancel; archive keeps roster read-only', (tester) async {
    final repo = _withGroup();
    when(() => repo.remove(1, 34)).thenAnswer((_) async => ApiResult.success(true));
    when(() => repo.archive(1)).thenAnswer((_) async => ApiResult.success(_group(archived: true)));
    await _mount(tester, repo);
    await _tap(tester, find.text('Tujuan Binaan'));
    await _tap(tester, find.byTooltip('Keluarkan Siswa Uji'));
    await _tap(tester, find.text('Batal'));
    verifyNever(() => repo.remove(1, 34));
    await _tap(tester, find.byTooltip('Keluarkan Siswa Uji'));
    await _tap(tester, find.text('Keluarkan siswa'));
    verify(() => repo.remove(1, 34)).called(1);
    await _tap(tester, find.text('Arsipkan'));
    await _tap(tester, find.text('Batal'));
    verifyNever(() => repo.archive(1));
    await _tap(tester, find.text('Arsipkan'));
    expect(find.textContaining('tidak dapat diaktifkan kembali'), findsOneWidget);
    await _tap(tester, find.text('Arsipkan kelompok'));
    verify(() => repo.archive(1)).called(1);
    expect(find.textContaining('Hanya baca'), findsOneWidget);
    expect(find.text('Siswa Uji'), findsOneWidget);
    expect(find.text('Edit kelompok'), findsNothing);
    expect(find.text('Tambah atau pindah siswa'), findsNothing);
    expect(find.byTooltip('Keluarkan Siswa Uji'), findsNothing);
  });
}
