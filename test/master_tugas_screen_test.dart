import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/features/karakter/data/karakter_luhur.dart';
import 'package:pkgenerus_app/features/karakter/data/karakter_luhur_repository.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/features/master_tugas/application/master_tugas_provider.dart';
import 'package:pkgenerus_app/features/master_tugas/data/master_tugas_repository.dart';
import 'package:pkgenerus_app/features/master_tugas/presentation/master_tugas_screen.dart';

class _Repository extends Mock implements MasterTugasRepository {}

class _Catalog extends Mock implements KarakterLuhurRepository {}

MasterTugas _task(int id, String name, {bool active = true, int? link}) =>
    MasterTugas.fromJson({
      'id': id,
      'nama': name,
      'kategori': 'harian',
      'poin': 10,
      'jenis_penyelesaian': 'checklist',
      'is_active': active,
      'karakter_luhur_id': link,
    });

ApiResult<Paginated<MasterTugas>> _page(
  List<MasterTugas> items, {
  int current = 1,
  int last = 1,
}) => ApiResult.success(Paginated(
  items: items,
  meta: PageMeta(
    currentPage: current,
    lastPage: last,
    perPage: 1,
    total: last == 1 ? items.length : last,
  ),
));

Future<void> _mount(WidgetTester tester, _Repository repository, {_Catalog? catalog}) =>
    tester.pumpWidget(ProviderScope(
      overrides: [
        masterTugasRepositoryProvider.overrideWithValue(repository),
        if (catalog != null) karakterLuhurRepositoryProvider.overrideWithValue(catalog),
      ],
      child: const MaterialApp(home: MasterTugasScreen.admin()),
    ));

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  testWidgets('narrow scaled layout clears add action and localizes dates and empty state', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repository();
    when(() => repo.list()).thenAnswer((_) async => _page([
      _task(1, 'Tugas pertama'),
      MasterTugas.fromJson({'id': 2, 'nama': 'Tugas kedua', 'tanggal_mulai': '2026-08-17',
        'kategori': 'harian', 'poin': 10, 'jenis_penyelesaian': 'checklist', 'is_active': true}),
    ]));
    when(() => repo.list(status: 'expired')).thenAnswer((_) async => _page([]));
    await _mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('Mulai: 17 Agu 2026'), findsOneWidget);
    final add = tester.getRect(find.widgetWithText(FilledButton, 'Tambah tugas'));
    expect(tester.getRect(find.widgetWithText(TextButton, 'Ubah tautan karakter').last).bottom, lessThan(add.top));
    await tester.ensureVisible(find.text('Selesai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selesai'));
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada tugas dengan status Selesai.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter ulang dari halaman satu dan pertahankan saat memuat lagi', (tester) async {
    final repo = _Repository();
    final ended = MasterTugas.fromJson({
      'id': 2, 'nama': 'Lama', 'status': 'expired', 'is_active': false,
      'kategori': 'harian', 'poin': 5, 'jenis_penyelesaian': 'checklist',
      'karakter_luhur_id': 123, 'karakter_luhur': {'nomor': 2, 'nama': 'Jujur'},
    });
    when(() => repo.list()).thenAnswer((_) async => _page([_task(1, 'Baru')]));
    when(() => repo.list(status: 'expired')).thenAnswer((_) async => _page([ended], last: 2));
    when(() => repo.list(status: 'expired', page: 2)).thenAnswer((_) async =>
        _page([_task(3, 'Lain')], current: 2, last: 2));
    await _mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selesai'));
    await tester.pumpAndSettle();
    expect(find.text('Baru'), findsNothing);
    expect(find.text('2. Jujur'), findsOneWidget);
    expect(find.text('Selesai'), findsNWidgets(2));
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(find.text('Lain'), findsOneWidget);
    await tester.tap(find.text('Semua'));
    await tester.pumpAndSettle();
    expect(find.text('Baru'), findsOneWidget);
    expect(find.text('Lama'), findsNothing);
  });

  testWidgets('ubah detail dan nonaktifkan tanpa kehilangan tautan', (tester) async {
    final repo = _Repository();
    final task = _task(17, 'Baca', link: 9);
    when(() => repo.list(page: 1)).thenAnswer((_) async => _page([task]));
    when(() => repo.updateDetails(17, any())).thenAnswer((_) async => ApiResult.success(task));
    await _mount(tester, repo);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah tugas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tugas aktif'));
    await tester.enterText(find.byKey(const ValueKey('nama')), 'Baca ulang');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Simpan tugas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan tugas'));
    await tester.pumpAndSettle();
    final data = verify(() => repo.updateDetails(17, captureAny())).captured.single as Map;
    expect(data['nama'], 'Baca ulang');
    expect(data['is_active'], false);
    expect(data['karakter_luhur_id'], 9);
    verifyNever(() => repo.create(any()));
  });

  testWidgets('pagination menunggu aksi dan dapat dicoba lagi tanpa menghapus daftar', (tester) async {
    final repo = _Repository();
    final first = Completer<ApiResult<Paginated<MasterTugas>>>();
    when(() => repo.list(page: 1)).thenAnswer((_) => first.future);
    var pageTwoAttempts = 0;
    when(() => repo.list(page: 2)).thenAnswer((_) async {
      if (++pageTwoAttempts == 1) return ApiResult.failure('Koneksi gagal.');
      return _page([_task(2, 'Zikir')], current: 2, last: 2);
    });

    await _mount(tester, repo);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    first.complete(_page([_task(1, 'Baca buku', active: false)], last: 2));
    await tester.pumpAndSettle();
    expect(find.text('Tidak aktif'), findsOneWidget);
    verifyNever(() => repo.list(page: 2));

    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(find.text('Koneksi gagal.'), findsOneWidget);
    expect(find.text('Baca buku'), findsOneWidget);
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('Baca buku'), findsOneWidget);
    expect(find.text('Zikir'), findsOneWidget);
    expect(find.text('Muat lebih banyak'), findsNothing);
    expect(pageTwoAttempts, 2);
  });

  testWidgets('pilih ID katalog, lalu ubah atau hapus tautan tanpa mengubah tugas', (tester) async {
    final repo = _Repository();
    final catalog = _Catalog();
    final character = KarakterLuhur(id: 123, nomor: 2, slug: 'jujur', nama: 'Jujur');
    when(() => catalog.list()).thenAnswer((_) async => ApiResult.success([character]));
    int? link;
    MasterTugas task() => _task(18, 'Baca buku', link: link);
    when(() => repo.list(page: 1)).thenAnswer((_) async => _page([task()]));
    when(() => repo.create(any())).thenAnswer((call) async {
      link = (call.positionalArguments.single as Map)['karakter_luhur_id'] as int?;
      return ApiResult.success(task(), statusCode: 201);
    });
    when(() => repo.updateKarakterLink(18, null)).thenAnswer((_) async {
      link = null;
      return ApiResult.success(task());
    });
    await _mount(tester, repo, catalog: catalog);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah tugas'));
    await tester.pumpAndSettle();
    final name = find.byKey(const ValueKey('nama'));
    final points = find.byKey(const ValueKey('poin'));
    await tester.enterText(name, 'Baca buku');
    await tester.ensureVisible(points);
    await tester.enterText(points, '10');
    tester.testTextInput.hide();
    final field = find.text('Karakter Luhur (opsional)');
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2. Jujur'));
    await tester.pumpAndSettle();
    final create = find.text('Simpan tugas');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(link, 123);
    expect(find.text('Tertaut ke karakter (ID 123)'), findsOneWidget);

    await tester.tap(find.text('Ubah tautan karakter'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Simpan tautan');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.tap(find.byTooltip('Hapus pilihan karakter'));
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    verify(() => repo.updateKarakterLink(18, null)).called(1);
    expect(find.text('Belum ditautkan ke karakter'), findsOneWidget);
  });

  testWidgets('validasi form dan simpan sekali, lalu muat ulang halaman pertama', (tester) async {
    final repo = _Repository();
    final created = Completer<ApiResult<MasterTugas>>();
    final task = _task(1, 'Baca buku');
    var pageLoads = 0;
    when(() => repo.list(page: 1)).thenAnswer((_) async {
      return _page(pageLoads++ == 0 ? [] : [task]);
    });
    when(() => repo.create(any())).thenAnswer((_) => created.future);
    await _mount(tester, repo);
    await tester.pumpAndSettle();
    expect(find.text('Belum ada master tugas.'), findsOneWidget);
    await tester.tap(find.text('Tambah tugas'));
    await tester.pumpAndSettle();

    final save = find.widgetWithText(FilledButton, 'Simpan tugas');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Wajib diisi.'), findsWidgets);
    verifyNever(() => repo.create(any()));

    final name = find.byKey(const ValueKey('nama'));
    final points = find.byKey(const ValueKey('poin'));
    await tester.ensureVisible(name);
    await tester.enterText(name, ' Baca buku ');
    await tester.ensureVisible(points);
    await tester.enterText(points, '10');
    await tester.ensureVisible(save);
    // Simulate a second tap before the disabled button is rebuilt.
    final onPressed = tester.widget<FilledButton>(save).onPressed!;
    onPressed();
    onPressed();
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    final payload = verify(() => repo.create(captureAny())).captured.single;
    expect(payload, {
      'nama': 'Baca buku',
      'kategori': 'harian',
      'poin': 10,
      'jenis_penyelesaian': 'checklist',
      'tanggal_mulai': null,
      'tanggal_selesai': null,
      'allows_photo_proof': false,
      'allows_voice_note_proof': false,
    });

    created.complete(ApiResult.success(task, statusCode: 201));
    await tester.pumpAndSettle();
    expect(find.text('Baca buku'), findsOneWidget);
    expect(find.text('Tugas ditambahkan.'), findsOneWidget);
    expect(pageLoads, 2);
  });
}
