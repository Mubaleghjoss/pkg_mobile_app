import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pkgenerus_app/core/network/api_result.dart';
import 'package:pkgenerus_app/core/network/paginated.dart';
import 'package:pkgenerus_app/features/master_tugas/application/master_tugas_provider.dart';
import 'package:pkgenerus_app/features/master_tugas/data/master_tugas_repository.dart';
import 'package:pkgenerus_app/features/master_tugas/presentation/master_tugas_screen.dart';

class _Repository extends Mock implements MasterTugasRepository {}

MasterTugas _task(int id, String name, {bool active = true}) => MasterTugas.fromJson({
  'id': id, 'nama': name, 'kategori': 'harian', 'poin': 10,
  'jenis_penyelesaian': 'checklist', 'is_active': active,
});

ApiResult<Paginated<MasterTugas>> _page(List<MasterTugas> items, {int current = 1, int last = 1}) => ApiResult.success(Paginated(
  items: items,
  meta: PageMeta(currentPage: current, lastPage: last, perPage: 1, total: last == 1 ? items.length : last),
));

Future<void> _mount(WidgetTester tester, _Repository repository) => tester.pumpWidget(ProviderScope(
  overrides: [masterTugasRepositoryProvider.overrideWithValue(repository)],
  child: const MaterialApp(home: MasterTugasScreen.admin()),
));

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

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

  testWidgets('validasi form dan simpan sekali, lalu muat ulang halaman pertama', (tester) async {
    final repo = _Repository();
    final created = Completer<ApiResult<MasterTugas>>();
    final task = _task(1, 'Baca buku');
    var pageLoads = 0;
    when(() => repo.list(page: 1)).thenAnswer((_) async => _page(pageLoads++ == 0 ? [] : [task]));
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
