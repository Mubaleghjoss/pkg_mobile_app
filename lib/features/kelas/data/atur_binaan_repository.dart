import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_result.dart';
import '../../../core/network/paginated.dart';
import '../domain/binaan.dart';

const _base = '/admin/binaan-pamong';

enum BinaanOperation { add, end, move }

enum BinaanFilter {
  all('Semua'), unassigned('Belum dibina'), here('Di sini'),
  other('Pamong lain'), conflict('Konflik');

  const BinaanFilter(this.label);
  final String label;
}

typedef BinaanCandidate = ({
  int id,
  String nama,
  String nis,
  String? schoolGrade,
  bool isAssigned,
  Map<int, String> owners,
  ({int id, String name})? groupOwner,
});

typedef BinaanPair = ({
  int pamongId,
  int siswaId,
  bool isAssigned,
  bool changed,
});

class AturBinaanRepository {
  AturBinaanRepository(this._dio, {required this.sessionOptions});

  final Dio _dio;
  final Future<Options?> Function() sessionOptions;

  Future<ApiResult<Paginated<BinaanPamong>>> pamong(int page, String search) =>
      _lookup('$_base/lookup/pamong', page, search, (row) => BinaanPamong(
        pamongId: row['pamong_id'] as int,
        nama: row['nama'] as String,
        username: row['username'] as String? ?? '',
        isActive: true,
        jumlahBinaan: row['jumlah_binaan'] as int,
      ));

  Future<ApiResult<Paginated<BinaanCandidate>>> siswa(
    int pamongId, int page, String search, {BinaanFilter filter = BinaanFilter.all}
  ) => _lookup('$_base/$pamongId/lookup/siswa', page, search, (row) => (
    id: row['id'] as int,
    nama: row['nama'] as String,
    nis: row['nis'] as String? ?? '',
    schoolGrade: row['school_grade'] as String?,
    isAssigned: row['is_assigned'] as bool,
    owners: <int, String>{
      for (final owner in row['owners'] as List? ?? const [])
        owner['id'] as int: owner['name'] as String? ?? 'Pamong #${owner['id']}',
    },
    groupOwner: row['group_owner'] == null ? null : (
      id: row['group_owner']['id'] as int,
      name: row['group_owner']['name'] as String? ?? 'Tanpa nama',
    ),
  ), filter: filter);

  Future<ApiResult<BinaanPair>> updatePair(
    int pamongId, int siswaId, BinaanOperation operation, {List<int>? expectedOwners}
  ) => _request(
    (options) => _dio.patch<dynamic>(
      '$_base/$pamongId/siswa',
      data: {
        'siswa_id': siswaId, 'operation': operation.name,
        if (operation == BinaanOperation.move) ...{
          'expected_pamong_ids': expectedOwners, 'confirmed': true,
        },
      },
      options: options.copyWith(contentType: Headers.jsonContentType),
    ),
    (body) {
      final row = body['data'] as Map<String, dynamic>;
      final pair = (
        pamongId: row['pamong_id'] as int,
        siswaId: row['siswa_id'] as int,
        isAssigned: row['is_assigned'] as bool,
        changed: row['changed'] as bool,
      );
      if (pair.pamongId != pamongId || pair.siswaId != siswaId) {
        throw const FormatException('Pasangan pada respons server tidak cocok.');
      }
      return pair;
    },
  );

  Future<ApiResult<Paginated<T>>> _lookup<T>(
    String path, int page, String search, T Function(Map<String, dynamic>) parse,
    {BinaanFilter filter = BinaanFilter.all}
  ) => _request(
    (options) => _dio.get<dynamic>(path, queryParameters: {
      'page': page,
      'per_page': 20,
      if (filter != BinaanFilter.all) 'filter': filter.name,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    }, options: options),
    (body) {
      final items = (body['data'] as List).cast<Map<String, dynamic>>()
          .map(parse).toList(growable: false);
      return Paginated(items: items, meta: PageMeta.fromResponse(body, itemCount: items.length));
    },
  );

  Future<ApiResult<T>> _request<T>(
    Future<Response<dynamic>> Function(Options) send,
    T Function(Map<String, dynamic>) parse,
  ) async {
    try {
      final options = await sessionOptions();
      if (options == null) {
        return ApiResult.failure('Sesi berakhir. Silakan masuk kembali.', statusCode: 401);
      }
      final result = ApiResponseMapper.map(await send(options));
      if (result.ok && result.data?['success'] == true) {
        return ApiResult.success(parse(result.data!), statusCode: result.statusCode);
      }
      return ApiResult.failure(result.error ?? 'Respons server tidak valid.',
        statusCode: result.statusCode, fieldErrors: result.fieldErrors);
    } catch (e) {
      final result = ApiResponseMapper.mapError(e);
      return ApiResult.failure(result.error ?? 'Permintaan gagal.',
        statusCode: result.statusCode, fieldErrors: result.fieldErrors);
    }
  }
}
