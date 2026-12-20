import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/api_config.dart';
import 'package:pkgenerus_app/features/materi/data/materi.dart';
import 'package:pkgenerus_app/features/materi/presentation/materi_pdf_reader_screen.dart';

void main() {
  test('MateriPdf membaca nama dokumen dari payload API Laravel', () {
    final pdf = MateriPdf.fromJson({
      'nama': 'Panduan Pembinaan.pdf',
      'url': 'https://pkgenerus.my.id/storage/materi/panduan.pdf',
    });

    expect(pdf.name, 'Panduan Pembinaan.pdf');
    expect(pdf.url, contains('/storage/materi/'));
  });

  test(
    'share URL emulator mengikuti batasan build dengan base production',
    () {
      final url = materiShareUrl(
        'http://10.0.2.2:8010/storage/materi/file.pdf',
        baseUrl: 'https://pkgenerus.my.id',
      );

      expect(url, ApiConfig.staging ? '' : 'https://pkgenerus.my.id/storage/materi/file.pdf');
      expect(url, isNot(contains('10.0.2.2')));
    },
  );

  test('share URL relatif memakai origin staging atau base production', () {
    expect(
      materiShareUrl(
        '/storage/materi/file.pdf',
        baseUrl: 'https://pkgenerus.my.id',
      ),
      ApiConfig.staging
          ? 'https://staging.pkgenerus.my.id/storage/materi/file.pdf'
          : 'https://pkgenerus.my.id/storage/materi/file.pdf',
    );
  });

  test('share URL lokal ditolak staging dan tetap lokal pada emulator', () {
    expect(
      materiShareUrl(
        'http://10.0.2.2:8010/storage/materi/file.pdf',
        baseUrl: 'http://10.0.2.2:8010',
      ),
      ApiConfig.staging ? '' : 'http://10.0.2.2:8010/storage/materi/file.pdf',
    );
    if (ApiConfig.staging) {
      const allowed = 'https://staging.pkgenerus.my.id/storage/materi/file.pdf';
      expect(materiShareUrl(allowed), allowed);
      expect(materiShareUrl('https://pkgenerus.my.id/storage/materi/file.pdf'), '');
    }
  });
}
