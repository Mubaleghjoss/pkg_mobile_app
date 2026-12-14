import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/kelompok_binaan/data/kelompok_binaan_repository.dart';

const _base = '/admin/kelompok-binaan';
const _pamong = {'id': 12, 'name': 'Pamong A', 'status': 'active'};
const _group = {'id': 1, 'nama': 'Binaan A', 'pamong_id': 12, 'pamong': _pamong, 'archived_at': null, 'anggota_count': 3};
const _student = {'id': 34, 'nama': 'Siswa A', 'nis': '0034', 'school_grade': 'VII'};

void main() {
  late Dio dio;
  late KelompokBinaanRepository repo;
  late List<RequestOptions> requests;
  late (int, Map<String, dynamic>) Function(RequestOptions) respond;
  setUp(() {
    dio = Dio(BaseOptions(validateStatus: (_) => true));
    addTearDown(dio.close);
    requests = [];
    repo = KelompokBinaanRepository(dio);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final (status, body) = respond(request);
      handler.resolve(Response(requestOptions: request, statusCode: status, data: body));
    }));
  });

  test('reads filtered groups, roster, active pamong and cross-class assignments', () async {
    respond = (request) => (200, {
      'success': true,
      'data': switch (request.path) {
        _base => [_group],
        '$_base/lookup/pamong' => [_pamong],
        '$_base/lookup/siswa' => [{..._student, 'kelompok_binaan_id': 2, 'kelompok_binaan_nama': 'Asal'}],
        _ => [_student],
      },
      'meta': {'current_page': 2, 'last_page': 3, 'per_page': 20, 'total': 45},
    });
    final groups = (await repo.groups(2, '  A ', KelompokStatus.all)).data!;
    expect(groups.items.single.jumlahAnggota, 3);
    expect(groups.meta.currentPage, 2);
    expect(groups.meta.hasMore, isTrue);
    expect((await repo.anggota(1, 2, '0034')).data!.items.single.nis, '0034');
    expect((await repo.pamong(2, 'Pamong')).data!.items.single.id, 12);
    final student = (await repo.siswa(2, '0034')).data!.items.single;
    expect((student.kelas, student.kelompokId, student.kelompokNama), ('VII', 2, 'Asal'));
    expect(requests.map((r) => [r.method, r.path, r.queryParameters]), [
      ['GET', _base, {'page': 2, 'q': 'A', 'status': 'all'}],
      ['GET', '$_base/1/anggota', {'page': 2, 'q': '0034'}],
      ['GET', '$_base/lookup/pamong', {'page': 2, 'q': 'Pamong'}],
      ['GET', '$_base/lookup/siswa', {'page': 2, 'q': '0034'}],
    ]);
  });

  test('writes only contract payloads and removes membership by group and student', () async {
    respond = (request) => switch (request.method) {
      'DELETE' => (200, {'success': true}),
      'PUT' => (200, {'success': true, 'data': {'kelompok_binaan_id': 1, 'siswa_id': 34}}),
      _ => (request.path == _base ? 201 : 200, {
        'success': true,
        'data': {..._group, if (request.path.endsWith('/archive')) 'archived_at': '2026-08-01T10:00:00Z'},
      }),
    };
    expect((await repo.save(nama: 'Binaan A', pamongId: 12)).statusCode, 201);
    expect((await repo.save(id: 1, nama: 'Binaan B')).ok, isTrue);
    expect((await repo.assign(1, 34)).ok, isTrue);
    expect((await repo.remove(1, 34)).ok, isTrue);
    expect((await repo.archive(1)).data!.archived, isTrue);
    expect(requests.map((r) => [r.method, r.path, r.data]), [
      ['POST', _base, {'nama': 'Binaan A', 'pamong_id': 12}],
      ['PATCH', '$_base/1', {'nama': 'Binaan B'}],
      ['PUT', '$_base/1/anggota', {'siswa_id': 34}],
      ['DELETE', '$_base/1/anggota/34', null],
      ['POST', '$_base/1/archive', null],
    ]);
  });

  test('surfaces eligibility validation, archived conflict and forbidden sessions', () async {
    respond = (_) => (422, {'errors': {'pamong_id': ['Pilih pamong aktif.']}});
    expect((await repo.save(nama: 'A', pamongId: 12)).fieldErrors, {'pamong_id': ['Pilih pamong aktif.']});
    respond = (_) => (409, {});
    expect((await repo.assign(1, 34)).error, contains('diarsipkan'));
    respond = (_) => (403, {});
    expect((await repo.groups(1, '', KelompokStatus.active)).isForbidden, isTrue);
    final guarded = KelompokBinaanRepository(dio, sessionOptions: () async => null);
    expect((await guarded.remove(1, 34)).isForbidden, isTrue);
    expect(requests, hasLength(3));
  });
}
