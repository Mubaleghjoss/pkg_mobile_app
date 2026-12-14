import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/karakter/application/karakter_providers.dart';
import 'package:pkgenerus_app/features/karakter/data/karakter_luhur.dart';
import 'package:pkgenerus_app/features/karakter/presentation/karakter_reader_screen.dart';

class _TutorialSelesai extends TutorialController {
  @override
  bool build() => true;
}

void main() {
  test('parses structured penerapan map and skips empty penerapan', () {
    final full = KarakterLuhur.fromJson({
      'id': 1,
      'nomor': 1,
      'slug': 'berakhlak-mulia',
      'nama': 'Berakhlak Mulia',
      'definisi': 'Berperilaku sopan dan jujur.',
      'studi_kasus': ['Menyapa guru', 'Membantu teman'],
      'penerapan': {
        'benar': ['Menyapa guru dengan senyum.'],
        'salah': ['Berkata kasar.'],
        'dampak_positif': ['Disukai banyak orang.'],
        'dampak_negatif': ['Dijauhi lingkungan.'],
      },
    });

    final penerapanSection = full.sections.firstWhere(
      (s) => s.title == 'Cara menerapkan',
    );
    expect(penerapanSection.penerapan, isNotNull);
    expect(penerapanSection.penerapan!.benar, ['Menyapa guru dengan senyum.']);
    expect(penerapanSection.penerapan!.salah, ['Berkata kasar.']);
    expect(penerapanSection.body.contains('{benar:'), isFalse);

    final empty = KarakterLuhur.fromJson({
      'id': 2,
      'nomor': 2,
      'slug': 'jujur',
      'nama': 'Jujur',
      'definisi': 'Berkata sesuai kenyataan.',
      'penerapan': {
        'benar': <String>[],
        'salah': <String>[],
        'dampak_positif': <String>[],
        'dampak_negatif': <String>[],
      },
    });
    expect(
      empty.sections.any((s) => s.title == 'Cara menerapkan'),
      isFalse,
    );
  });

  test('preserves unknown and nested content without raw JSON', () {
    final model = KarakterLuhur.fromJson({
      'nama': 'Jujur',
      'studi_kasus': {'sekolah': ['Berkata jujur', {'rumah': 'Minta maaf'}]},
      'penerapan': '{"benar":["Jujur"],"contoh_lain":{"rumah":["Membantu"]}}',
      'tips_amal': '["Berdoa", "Bersyukur"]',
    });
    final section = model.sections.firstWhere((s) => s.title == 'Cara menerapkan');
    expect(section.penerapan!.benar, ['Jujur']);
    expect(section.penerapan!.lainnya['contoh_lain']!.single, contains('Membantu'));
    expect(model.studiKasusItems.single, contains('Minta maaf'));
    expect(model.tipsAmal, contains('Bersyukur'));
    expect(model.tipsAmal, isNot(contains('["')));
  });

  test('Dart map string renders every category without losing commas', () {
    const raw = '{benar: [Menyapa guru, teman], salah: [Berkata kasar], dampak_positif: [Disukai], dampak_negatif: [Dijauhi], tambahan: [Tetap ramah]}';
    final model = KarakterLuhur.fromJson({'nama': 'Baik', 'penerapan': raw});
    final detail = model.sections.single.penerapan!;
    expect(detail.benar, ['Menyapa guru, teman']);
    expect(detail.salah, ['Berkata kasar']);
    expect(detail.dampakPositif, ['Disukai']);
    expect(detail.dampakNegatif, ['Dijauhi']);
    expect(detail.lainnya['tambahan'], ['Tetap ramah']);
    expect(KarakterLuhur.fromJson({'nama': 'Baik', 'penerapan': '{benar: [belum selesai}'}).sections.single.body, '{benar: [belum selesai}');
  });

  test('plain, malformed and empty content remain readable or absent', () {
    for (final text in ['Bersikap baik', '{bukan json']) {
      final model = KarakterLuhur.fromJson({'nama': 'Baik', 'penerapan': text});
      expect(model.sections.single.body, text);
    }
    final empty = KarakterLuhur.fromJson({
      'nama': 'Baik',
      'penerapan': '{"benar":[],"lain":{}}',
      'studi_kasus': [],
    });
    expect(empty.sections, isEmpty);
  });

  test('preserves paragraphs, list boundaries, and colliding labels', () {
    final model = KarakterLuhur.fromJson({
      'nama': 'Baik',
      'studi_kasus': 'Paragraf pertama.\n\nParagraf kedua.\nBaris lanjutan.',
      'tips_amal': ['Pertama\n\nLanjutan', 'Kedua'],
      'penerapan': {'contoh_lain': ['Satu'], 'contoh lain': ['Dua']},
      'dalil_quran': [{'arab': 'النص', 'terjemahan': 'Arti\nlanjutan', 'sumber': 'QS 1'}],
    });
    expect(model.studiKasusItems.single, 'Paragraf pertama.\n\nParagraf kedua.\nBaris lanjutan.');
    expect(model.tipsAmalItems, ['Pertama\n\nLanjutan', 'Kedua']);
    expect(model.penerapanDetail!.lainnya.length, 2);
    expect(model.dalilQuran, contains('Arti\nlanjutan'));
    const ambiguous = '{benar: [teks, salah: [isi]], salah: [lain]}';
    expect(KarakterLuhur.fromJson({'nama': 'A', 'penerapan': ambiguous}).penerapan, ambiguous);
    expect(KarakterLuhur.fromJson({'nama': 'A', 'penerapan': ambiguous}).penerapanDetail, isNull);
  });

  testWidgets('KarakterReaderScreen renders structured Cara menerapkan cards', (
    tester,
  ) async {
    final detail = KarakterLuhur.fromJson({
      'id': 1,
      'nomor': 1,
      'slug': 'berakhlak-mulia',
      'nama': 'Berakhlak Mulia',
      'kategori': 'Tri Sukses Generus',
      'penerapan': {
        'benar': ['Menyapa guru dengan senyum.'],
        'salah': ['Berkata kasar.'],
        'dampak_positif': ['Disukai banyak orang.'],
        'dampak_negatif': ['Dijauhi lingkungan.'],
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tutorialSelesaiProvider.overrideWith(_TutorialSelesai.new),
          karakterDetailProvider('berakhlak-mulia').overrideWith(
            (ref) async => detail,
          ),
          karakterListProvider.overrideWith((ref) async => [detail]),
        ],
        child: const MaterialApp(
          home: KarakterReaderScreen(slug: 'berakhlak-mulia'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cara menerapkan'), findsOneWidget);
    expect(find.text('Perilaku Benar'), findsOneWidget);
    expect(find.text('Yang Perlu Dihindari'), findsOneWidget);
    expect(find.text('Dampak Positif'), findsOneWidget);
    expect(find.text('Dampak Negatif'), findsOneWidget);
    expect(find.text('Menyapa guru dengan senyum.'), findsOneWidget);
    expect(find.textContaining('{benar:'), findsNothing);
  });
}
