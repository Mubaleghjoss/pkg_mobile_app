import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/master_tugas/data/master_tugas_repository.dart';

const _inactive = {
  'id': 18,
  'nama': 'Baca buku',
  'kategori': 'harian',
  'poin': 10,
  'jenis_penyelesaian': 'klik',
  'target_klik': 5,
  'is_active': false,
  'tanggal_mulai': '2026-08-01',
  'allows_voice_note_proof': true,
  'voice_note_max_seconds': 120,
  'proof_requirement': 'required_any',
};

void main() {
  test('GET meminta satu halaman, mempertahankan urutan dan status nonaktif', () async {
    final dio = Dio();
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {
          'data': [_inactive, {..._inactive, 'id': 3, 'nama': 'Zikir', 'is_active': true}],
          'meta': {'current_page': 2, 'last_page': 3, 'per_page': 2, 'total': 5},
        },
      ));
    }));

    final result = await MasterTugasRepository(dio).list(page: 2);

    expect(requests.single.method, 'GET');
    expect(requests.single.path, '/admin/tugas-pkg/master');
    expect(requests.single.queryParameters, {'page': 2});
    expect(result.ok, isTrue);
    final page = result.data!;
    expect(page.items.map((item) => item.id), [18, 3]);
    expect(page.items.first.isActive, isFalse);
    expect(page.items.first.tanggalMulai, '2026-08-01');
    expect(page.items.first.targetKlik, 5);
    expect(page.items.first.allowsVoiceNoteProof, isTrue);
    expect(page.items.first.voiceNoteMaxSeconds, 120);
    expect(page.meta.currentPage, 2);
    expect(page.meta.lastPage, 3);
    expect(page.meta.perPage, 2);
    expect(page.meta.total, 5);
    expect(page.meta.hasMore, isTrue);
    await MasterTugasRepository(dio).list(page: 2, status: 'expired');
    expect(requests.last.queryParameters, {'page': 2, 'status': 'expired'});
  });

  test('PATCH hanya mengirim ID katalog, dan null untuk menghapus tautan', () async {
    final dio = Dio();
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {'data': {..._inactive, ...options.data as Map<String, dynamic>}},
      ));
    }));
    final repo = MasterTugasRepository(dio);
    expect((await repo.updateKarakterLink(18, 123)).data?.karakterLuhurId, 123);
    expect((await repo.updateKarakterLink(18, null)).data?.karakterLuhurId, isNull);
    expect(requests.map((r) => r.method), ['PATCH', 'PATCH']);
    expect(requests.map((r) => r.path), List.filled(2, '/admin/tugas-pkg/master/18'));
    expect(requests.map((r) => r.data), [
      {'karakter_luhur_id': 123},
      {'karakter_luhur_id': null},
    ]);
  });

  test('POST membaca data 201 dan meneruskan validasi Laravel 422', () async {
    final dio = Dio();
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      if (requests.length == 1) {
        handler.resolve(Response<dynamic>(
          requestOptions: options,
          statusCode: 201,
          data: {'data': {..._inactive, 'is_active': true}},
        ));
      } else {
        handler.reject(DioException.badResponse(
          statusCode: 422,
          requestOptions: options,
          response: Response<dynamic>(
            requestOptions: options,
            statusCode: 422,
            data: {'errors': {'nama': ['Nama tugas sudah digunakan.']}},
          ),
        ));
      }
    }));
    final repository = MasterTugasRepository(dio);
    final payload = Map<String, dynamic>.of(_inactive)
      ..remove('id')
      ..remove('is_active');

    final created = await repository.create(payload);
    final duplicate = await repository.create(payload);

    expect(requests, hasLength(2));
    expect(requests.first.method, 'POST');
    expect(requests.first.path, '/admin/tugas-pkg/master');
    expect(requests.first.data, payload);
    expect(created.statusCode, 201);
    expect(created.data?.isActive, isTrue);
    expect(duplicate.statusCode, 422);
    expect(duplicate.fieldErrors?['nama'], ['Nama tugas sudah digunakan.']);
  });
}
