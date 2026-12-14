import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/quran/data/quran_mushaf_preferences.dart';
import 'package:pkgenerus_app/features/quran/data/quran_reader_models.dart';
import 'package:pkgenerus_app/features/quran/data/quran_reader_repository.dart';
import 'package:pkgenerus_app/features/quran/presentation/mushaf_widgets.dart';
import 'package:pkgenerus_app/features/quran/presentation/qcf_mushaf_screen.dart';
import 'package:pkgenerus_app/features/quran/presentation/quran_reader_screen.dart';
import 'package:qcf_quran/qcf_quran.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bismillah = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<QuranReaderChapter> chapters;

  setUpAll(() async {
    chapters = await QuranReaderRepository().chapters();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget withChapters(Widget screen) {
    return ProviderScope(
      overrides: [
        quranChaptersProvider.overrideWith((ref) async => chapters),
      ],
      child: MaterialApp(home: screen),
    );
  }

  Widget buildMushaf({int? initialPage = 1}) =>
      withChapters(QcfMushafScreen(initialPage: initialPage));

  testWidgets('renders continuous multi-ayah page with Naskh Indonesia default', (
    tester,
  ) async {
    await tester.pumpWidget(buildMushaf());
    await tester.pumpAndSettle();

    expect(find.text('Al-Fatihah'), findsWidgets);
    expect(find.textContaining('Naskh Indonesia'), findsOneWidget);
    expect(find.textContaining('رَبِّ'), findsOneWidget);
    expect(find.textContaining('إِيَّاكَ'), findsOneWidget);
    expect(find.text(_bismillah), findsNothing);

    final ayahFlow = find.textContaining(_bismillah);
    expect(ayahFlow, findsOneWidget);
    final spans = (tester.widget<Text>(ayahFlow).textSpan! as TextSpan)
        .children!;
    expect((spans.first as TextSpan).text, '${chapters.first.ayahs.first.arabic} ');
    final badge = (spans[1] as WidgetSpan).child as AyahEndBadge;
    expect(badge.number, 1);
    expect(
      find.descendant(of: find.byWidget(badge), matching: find.text('١')),
      findsOneWidget,
    );
  });

  testWidgets('settings sheet switches text style and paper theme', (
    tester,
  ) async {
    await tester.pumpWidget(buildMushaf());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Pengaturan teks & tampilan'));
    await tester.pumpAndSettle();

    expect(find.text('Utsmani Modern'), findsOneWidget);
    expect(find.text('Mushaf Madinah'), findsOneWidget);

    await tester.tap(find.text('Utsmani Modern'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Gelap'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.textContaining('Utsmani Modern'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('quran_mushaf_style_v1'),
      QuranTextStyleOption.utsmaniModern.id,
    );
    expect(
      prefs.getString('quran_mushaf_theme_v1'),
      QuranPaperTheme.gelap.id,
    );
  });

  test('all 604 Mushaf pages cover the bundled 114 surahs in order', () {
    final expected = [
      for (final chapter in chapters)
        for (final ayah in chapter.ayahs) (chapter.number, ayah.number),
    ];
    final actual = <(int, int)>[];
    for (var page = 1; page <= totalPagesCount; page++) {
      final segments = getPageData(page);
      expect(segments, isNotEmpty, reason: 'page $page');
      for (final segment in segments.cast<Map>()) {
        final surah = segment['surah'] as int;
        final start = segment['start'] as int;
        final end = segment['end'] as int;
        expect(end, greaterThanOrEqualTo(start), reason: 'page $page');
        for (var ayah = start; ayah <= end; ayah++) {
          actual.add((surah, ayah));
        }
      }
    }
    expect(expected, hasLength(6236));
    expect(actual, expected);
  });

  test('only repeated opening basmalah is stripped in the real corpus', () {
    var prefixed = 0;
    for (final chapter in chapters) {
      for (final ayah in chapter.ayahs) {
        final text = ayah.arabic;
        final stripped = stripLeadingBismillah(chapter.number, ayah.number, text);
        final isHeaderAyah = chapter.number != 1 &&
            chapter.number != 9 &&
            ayah.number == 1;
        if (isHeaderAyah && text.startsWith(_bismillah)) {
          prefixed++;
          expect(stripped, text.substring(_bismillah.length).trimLeft());
          expect(stripped, isNotEmpty);
        } else {
          expect(stripped, text, reason: '${chapter.number}:${ayah.number}');
          if (isHeaderAyah) {
            expect(text, isNot(startsWith('بِسْمِ')), reason: '${chapter.number}:1');
          }
        }
      }
    }
    expect(prefixed, greaterThan(0));
    expect(chapters.first.ayahs.first.arabic, _bismillah);
    expect(chapters[8].ayahs.first.arabic, isNot(contains(_bismillah)));
    expect(chapters[26].ayahs[29].arabic, contains(_bismillah));
  });

  testWidgets('Mushaf shows one header basmalah for Al-Baqarah', (tester) async {
    await tester.pumpWidget(buildMushaf(initialPage: getPageNumber(2, 1)));
    await tester.pumpAndSettle();

    expect(find.text(_bismillah), findsOneWidget);
    expect(find.textContaining(_bismillah), findsOneWidget);
    final original = chapters[1].ayahs.first.arabic;
    expect(find.textContaining(original.substring(_bismillah.length).trimLeft()),
        findsOneWidget);
  });

  testWidgets('Mushaf shows no header basmalah for At-Taubah', (tester) async {
    await tester.pumpWidget(buildMushaf(initialPage: getPageNumber(9, 1)));
    await tester.pumpAndSettle();

    expect(find.textContaining(chapters[8].ayahs.first.arabic), findsOneWidget);
    expect(find.textContaining(_bismillah), findsNothing);
  });

  testWidgets('legacy per-ayah reader preserves the original prefixed ayah', (
    tester,
  ) async {
    await tester.pumpWidget(withChapters(const QuranReaderScreen(surahNumber: 2)));
    await tester.pumpAndSettle();

    final original = chapters[1].ayahs.first.arabic;
    expect(original, startsWith(_bismillah));
    expect(find.textContaining(original), findsOneWidget);
  });

  testWidgets('Mushaf footer stays above the bottom safe inset', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 36);
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(buildMushaf());
    await tester.pumpAndSettle();

    final footer = find.text('Hal. 1 / $totalPagesCount');
    final height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final bottomInset = 36 / tester.view.devicePixelRatio;
    expect(tester.getBottomLeft(footer).dy, lessThan(height - bottomInset));
  });

  testWidgets('cold Mushaf opens on the saved page without an explicit link', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'quran_mushaf_last_page_v1': 42});
    await tester.pumpWidget(buildMushaf(initialPage: null));
    await tester.pumpAndSettle();

    expect(find.byType(MushafPageCanvas), findsOneWidget);
    expect(tester.widget<MushafPageCanvas>(find.byType(MushafPageCanvas)).pageNumber,
        42);
    expect(find.textContaining('Hal. 42 /'), findsWidgets);
  });

  testWidgets('explicit Mushaf page takes precedence over the saved page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'quran_mushaf_last_page_v1': 42});
    await tester.pumpWidget(buildMushaf(initialPage: 2));
    await tester.pumpAndSettle();

    expect(find.text('Hal. 2 / $totalPagesCount'), findsOneWidget);
    expect(find.textContaining('Hal. 42 /'), findsNothing);
  });
}
