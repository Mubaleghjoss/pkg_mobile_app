import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pkgenerus_app/app/navigation/navigation_hubs.dart';
import 'package:pkgenerus_app/app/navigation/navigation_policy.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/auth/application/auth_controller.dart';
import 'package:pkgenerus_app/features/kelas/application/atur_binaan_provider.dart';
import 'package:pkgenerus_app/features/kelas/data/atur_binaan_repository.dart';
import 'package:pkgenerus_app/features/kelas/data/binaan_repository.dart';
import 'package:pkgenerus_app/features/kelas/domain/binaan.dart';
import 'package:pkgenerus_app/features/kelas/presentation/atur_binaan_screen.dart';
import 'package:pkgenerus_app/features/siswa/domain/siswa.dart';

class _Repo extends Mock implements AturBinaanRepository {}
class _Read extends Mock implements BinaanRepository {}
class _Auth extends AuthController {
  _Auth(this.initial);
  final AuthState initial;
  @override
  AuthState build() => initial;
  void replace(AuthState next) => state = next;
}

AuthState _auth(String role, {AuthActor actor = AuthActor.staff, DateTime? expiry, String token = 'test'}) => AuthState(
  status: AuthStatus.authenticated,
  session: AuthSession(token: token, expiresAt: expiry, username: 'User', role: role, permissions: const ['*'], actor: actor),
);

BinaanPamong _pamong(int count) => BinaanPamong(pamongId: 12, nama: 'Pamong A', username: 'pamong-a', isActive: true, jumlahBinaan: count);
const BinaanCandidate _siswa = (id: 87, nama: 'Generus A', nis: '00087', schoolGrade: 'sd_1', isAssigned: false, owners: <int,String>{}, groupOwner: null);
ApiResult<Paginated<T>> _page<T>(List<T> items, {int page = 1, int last = 1}) => ApiResult.success(Paginated(items: items,
  meta: PageMeta(currentPage: page, lastPage: last, perPage: 20, total: last > 1 ? 21 : items.length)));
ApiResult<BinaanPamongRingkasan> _index(int count) => ApiResult.success(BinaanPamongRingkasan(
  items: count == 0 ? [] : [_pamong(count)], totalPamong: count == 0 ? 0 : 1, totalBinaan: count, scope: 'semua'));

Future<_Auth> _mount(WidgetTester tester, _Repo repo, _Read read, {AuthState? auth}) async {
  final controller = _Auth(auth ?? _auth('admin'));
  await tester.pumpWidget(ProviderScope(overrides: [
    authControllerProvider.overrideWith(() => controller),
    aturBinaanRepositoryProvider.overrideWithValue(repo),
    binaanRepositoryProvider.overrideWithValue(read),
  ], child: const MaterialApp(home: AturBinaanScreen())));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('Atur Binaan is a separate admin-only path', () {
    const path = NavigationPolicy.aturBinaanPath;
    expect(path, isNot(NavigationPolicy.kelompokBinaanPath));
    expect(NavigationPolicy(_auth('admin')).redirectAuthenticated(path), isNull);
    for (final auth in [_auth('teacher'), _auth('guru'), _auth('pkg_manager'),
      _auth('admin', actor: AuthActor.siswa), _auth('admin', actor: AuthActor.ortu),
      _auth('admin', expiry: DateTime(2000))]) {
      final policy = NavigationPolicy(auth);
      expect(policy.redirectAuthenticated(path), policy.home);
    }
  });

  testWidgets('admin hub replaces prominent Kelompok Binaan link', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdminTasksHub(canManageBinaan: true))));
    final link = tester.widget<NavigationLink>(find.widgetWithText(NavigationLink, 'Atur Binaan'));
    expect(link.path, NavigationPolicy.aturBinaanPath);
    expect(find.text('Kelompok Binaan'), findsNothing);
    expect(find.text('Perlu Verifikasi'), findsOneWidget);
  });

  testWidgets('non-admin does not load any editor data', (tester) async {
    final repo = _Repo();
    final read = _Read();
    await _mount(tester, repo, read, auth: _auth('guru'));
    expect(find.textContaining('Hanya admin'), findsOneWidget);
    verifyZeroInteractions(repo);
    verifyZeroInteractions(read);
  });

  testWidgets('search and paginate, cancel, add and end only one pair, refreshing the legacy read', (tester) async {
    final repo = _Repo();
    final read = _Read();
    var count = 0;
    when(() => read.daftarPamong(search: '')).thenAnswer((_) async => _index(count));
    when(() => read.siswaBinaan(12)).thenAnswer((_) async => ApiResult.success(count == 0 ? <Siswa>[] : [Siswa.fromJson({'id': 87, 'nama': 'Generus A', 'nis': '00087'})]));
    when(() => repo.pamong(1, '')).thenAnswer((_) async => _page<BinaanPamong>([]));
    when(() => repo.pamong(1, 'pamong-a')).thenAnswer((_) async => _page([_pamong(0)]));
    when(() => repo.siswa(12, 1, '')).thenAnswer((_) async => _page<BinaanCandidate>([]));
    when(() => repo.siswa(12, 1, '00087')).thenAnswer((_) async => _page<BinaanCandidate>([count == 0 ? _siswa :
      (id: 87, nama: 'Generus A', nis: '00087', schoolGrade: 'sd_1', isAssigned: true, owners: {12: 'Pamong A'}, groupOwner: null)], last: 2));
    when(() => repo.siswa(12, 2, '00087')).thenAnswer((_) async => _page<BinaanCandidate>([], page: 2, last: 2));
    when(() => repo.updatePair(12, 87, BinaanOperation.add)).thenAnswer((_) async {
      count = 1;
      return ApiResult.success((pamongId: 12, siswaId: 87, isAssigned: true, changed: true));
    });
    when(() => repo.updatePair(12, 87, BinaanOperation.end)).thenAnswer((_) async {
      count = 0;
      return ApiResult.success((pamongId: 12, siswaId: 87, isAssigned: false, changed: true));
    });
    await _mount(tester, repo, read);
    await tester.enterText(find.byType(TextField), 'pamong-a');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('pamong-a · 0 generus'), findsOneWidget);
    await _tap(tester, find.text('Pamong A'));
    await _tap(tester, find.text('Lihat data binaan saat ini'));
    expect(find.text('Belum ada generus binaan.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '00087');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Halaman berikutnya'));
    expect(find.text('2 / 2'), findsOneWidget);
    await _tap(tester, find.byTooltip('Halaman sebelumnya'));
    expect(find.textContaining('NIS 00087 · Kelas 1 SD'), findsOneWidget);
    await _tap(tester, find.text('Tambah'));
    expect(find.textContaining('Akses verifikasi tugas PKG tidak berubah.'), findsOneWidget);
    await _tap(tester, find.text('Batal'));
    verifyNever(() => repo.updatePair(12, 87, BinaanOperation.add));
    await _tap(tester, find.text('Tambah'));
    await _tap(tester, find.text('Tambah binaan'));
    expect(find.text('1 generus binaan'), findsOneWidget);
    expect(find.text('Akhiri'), findsOneWidget);
    await _tap(tester, find.text('Akhiri'));
    await _tap(tester, find.text('Akhiri binaan'));
    expect(find.text('0 generus binaan'), findsOneWidget);
    expect(find.text('Tambah'), findsOneWidget);
    expect(find.text('Belum ada generus binaan.'), findsOneWidget);
    verify(() => repo.updatePair(12, 87, BinaanOperation.add)).called(1);
    verify(() => repo.updatePair(12, 87, BinaanOperation.end)).called(1);
    verify(() => read.siswaBinaan(12)).called(3);
    await _tap(tester, find.text('Ganti pamong'));
    await tester.enterText(find.byType(TextField), 'pamong-a');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('pamong-a · 0 generus'), findsOneWidget);
  });

  testWidgets('422 refreshes stale selections; 403 disables further editing', (tester) async {
    final repo = _Repo();
    final read = _Read();
    when(() => read.daftarPamong(search: '')).thenAnswer((_) async => _index(0));
    when(() => repo.pamong(1, '')).thenAnswer((_) async => _page([_pamong(0)]));
    when(() => repo.siswa(12, 1, '')).thenAnswer((_) async => _page([_siswa]));
    when(() => repo.updatePair(12, 87, BinaanOperation.add)).thenAnswer((_) async => ApiResult.failure('Validation failed', statusCode: 422, fieldErrors: {'pamong_id': ['Pilih akun Pamong aktif.']}));
    await _mount(tester, repo, read);
    await _tap(tester, find.text('Pamong A'));
    await _tap(tester, find.text('Tambah'));
    await _tap(tester, find.text('Tambah binaan'));
    expect(find.text('Pilih akun Pamong aktif.'), findsOneWidget);
    expect(find.text('Cari nama atau username pamong'), findsOneWidget);
    when(() => repo.siswa(12, 1, '')).thenAnswer((_) async => ApiResult.failure('Forbidden', statusCode: 403));
    await _tap(tester, find.text('Pamong A'));
    expect(find.textContaining('tidak memiliki izin'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Tambah'), findsNothing);
  });

  testWidgets('changing sessions while confirming cannot send an old write', (tester) async {
    final repo = _Repo();
    final read = _Read();
    when(() => read.daftarPamong(search: '')).thenAnswer((_) async => _index(0));
    when(() => repo.pamong(1, '')).thenAnswer((_) async => _page([_pamong(0)]));
    when(() => repo.siswa(12, 1, '')).thenAnswer((_) async => _page([_siswa]));
    final controller = await _mount(tester, repo, read);
    await _tap(tester, find.text('Pamong A'));
    await _tap(tester, find.text('Tambah'));
    controller.replace(_auth('admin', token: 'new-session'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Tambah binaan'));
    verifyNever(() => repo.updatePair(12, 87, BinaanOperation.add));
    expect(find.text('Cari nama atau username pamong'), findsOneWidget);
  });

  testWidgets('slow results from a previous query do not replace current results', (tester) async {
    final repo = _Repo();
    final read = _Read();
    final old = Completer<ApiResult<Paginated<BinaanPamong>>>();
    when(() => repo.pamong(1, '')).thenAnswer((_) async => _page([_pamong(0)]));
    when(() => repo.pamong(1, 'lama')).thenAnswer((_) => old.future);
    when(() => repo.pamong(1, 'baru')).thenAnswer((_) async => _page<BinaanPamong>([]));
    await _mount(tester, repo, read);
    await tester.enterText(find.byType(TextField), 'lama');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(find.byType(TextField), 'baru');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    old.complete(_page([_pamong(0)]));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada pamong yang cocok.'), findsOneWidget);
    expect(find.text('Pamong A'), findsNothing);
  });
}
