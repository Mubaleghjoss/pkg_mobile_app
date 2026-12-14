import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/materi/data/admin_materi_repository.dart';
import 'package:pkgenerus_app/features/materi/presentation/admin_pdf_picker.dart';

void main() {
  test('PDF reader rejects oversize, short and growing streams', () async {
    for (final size in [adminPdfLimit + 1, 0, 1, 3]) {
      await expectLater(readAdminPdf(Stream.value([1, 2]), size), throwsException);
    }
    expect(await readAdminPdf(Stream.value([1, 2]), 2), [1, 2]);
  });

  test('PDF create is inactive and replacement sends only the file', () async {
    final requests = <RequestOptions>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {'data': {}}));
    }));
    final repo = AdminMateriRepository(dio);
    final pdf = MultipartFile.fromBytes([1, 2], filename: 'test.pdf');
    await repo.saveMateri({'judul': 'A', 'is_active': true, 'pdf_path': 'ignored'}, pdf: pdf);
    await repo.replacePdf(7, pdf);
    expect(requests.last.path, '/admin/materi/7/pdf');
    expect(Map.fromEntries((requests.first.data as FormData).fields), {'judul': 'A', 'is_active': '0'});
    expect((requests.last.data as FormData).fields, isEmpty);
    expect((requests.last.data as FormData).files.single.key, 'pdf');
  });
}
