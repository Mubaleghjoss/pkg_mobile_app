import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/kelas/data/atur_binaan_repository.dart';

const _base = '/admin/binaan-pamong';

void main() {
  late Dio dio;
  late AturBinaanRepository repo;
  late List<RequestOptions> requests;
  late (int, Map<String, dynamic>) Function(RequestOptions) respond;

  setUp(() {
    requests = [];
    dio = Dio();
    addTearDown(dio.close);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final (status, body) = respond(request);
      handler.resolve(Response(requestOptions: request, statusCode: status, data: body));
    }));
    repo = AturBinaanRepository(dio, sessionOptions: () async => Options(extra: {'session-pinned': true}));
  });

  test('lookups preserve filtered pagination, empty pamong and pair-specific status', () async {
    respond = (request) => (200, {
      'success': true,
      'data': request.path.endsWith('/pamong')
          ? [{'pamong_id': 12, 'nama': 'Pamong A', 'username': 'pamong-a', 'jumlah_binaan': 0}]
          : [{'id': 87, 'nama': 'Generus A', 'nis': '00087', 'school_grade': 'sd_1', 'is_assigned': false}],
      'meta': {'current_page': 2, 'last_page': 3, 'per_page': 20, 'total': 45},
    });
    final pamong = (await repo.pamong(2, ' pamong-a ')).data!;
    expect(pamong.items.single.jumlahBinaan, 0);
    expect(pamong.meta.hasMore, isTrue);
    expect(pamong.meta.total, 45);
    final siswa = (await repo.siswa(12, 2, '00087')).data!.items.single;
    expect((siswa.nis, siswa.schoolGrade, siswa.isAssigned), ('00087', 'sd_1', false));
    expect(requests.map((r) => [r.method, r.path, r.queryParameters]), [
      ['GET', '$_base/lookup/pamong', {'page': 2, 'per_page': 20, 'search': 'pamong-a'}],
      ['GET', '$_base/12/lookup/siswa', {'page': 2, 'per_page': 20, 'search': '00087'}],
    ]);
    expect(requests.every((r) => r.extra['session-pinned'] == true), isTrue);
  });

  test('filtered lookup and confirmed transfer send the exact observed owners', () async {
    respond = (_) => (200, {'success': true, 'data': [
      {'id': 87, 'nama': 'A', 'is_assigned': false, 'owners': [{'id': 8, 'name': 'B'}]},
    ], 'meta': {'current_page': 1, 'last_page': 1, 'per_page': 20, 'total': 1}});
    final result = await repo.siswa(12, 1, '', filter: BinaanFilter.other);
    expect(requests.single.queryParameters['filter'], 'other');
    final owners = result.data!.items.single.owners;
    expect(owners, {8: 'B'});
    respond = (_) => (409, {'message': 'Berubah'});
    final move = await repo.updatePair(12, 87, BinaanOperation.move, expectedOwners: owners.keys.toList());
    expect(move.statusCode, 409);
    expect(requests.last.data, {'siswa_id': 87, 'operation': 'move', 'expected_pamong_ids': [8], 'confirmed': true});
  });

  test('writes one JSON pair per request, including idempotent results', () async {
    respond = (request) => (200, {'success': true, 'data': {
      'pamong_id': 12, 'siswa_id': 87, 'is_assigned': request.data['operation'] == 'add',
      'changed': requests.length == 1,
    }});
    final add = (await repo.updatePair(12, 87, BinaanOperation.add)).data!;
    final end = (await repo.updatePair(12, 87, BinaanOperation.end)).data!;
    expect((add.isAssigned, add.changed, end.isAssigned, end.changed), (true, true, false, false));
    expect(requests.map((r) => [r.method, r.path, r.contentType, r.data]), [
      ['PATCH', '$_base/12/siswa', 'application/json', {'siswa_id': 87, 'operation': 'add'}],
      ['PATCH', '$_base/12/siswa', 'application/json', {'siswa_id': 87, 'operation': 'end'}],
    ]);
  });

  test('preserves auth and validation status and never sends without a pinned session', () async {
    respond = (_) => (401, {});
    expect((await repo.pamong(1, '')).isUnauthorized, isTrue);
    respond = (_) => (403, {});
    expect((await repo.pamong(1, '')).isForbidden, isTrue);
    respond = (_) => (422, {'errors': {'siswa_id': ['Pilih Generus aktif.']}});
    expect((await repo.updatePair(12, 87, BinaanOperation.end)).fieldErrors, {'siswa_id': ['Pilih Generus aktif.']});
    final signedOut = AturBinaanRepository(dio, sessionOptions: () async => null);
    expect((await signedOut.updatePair(12, 87, BinaanOperation.add)).isUnauthorized, isTrue);
    expect(requests, hasLength(3));
  });
}
