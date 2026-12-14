import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_result.dart';
import '../../../core/network/paginated.dart';

const _base = '/admin/kelompok-binaan';

enum KelompokStatus { active, archived, all }

Map<String, dynamic> _object(Object? value) => Map<String, dynamic>.from(value as Map);

class KelompokBinaan {
  KelompokBinaan.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      nama = json['nama'] as String,
      pamong = PamongBinaan.fromJson(_object(json['pamong'])),
      archived = json['archived_at'] != null,
      jumlahAnggota = json['anggota_count'] as int;

  final int id;
  final String nama;
  final PamongBinaan pamong;
  final bool archived;
  final int jumlahAnggota;
}

class PamongBinaan {
  PamongBinaan.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      name = json['name'] as String;

  final int id;
  final String name;
}

class SiswaBinaan {
  SiswaBinaan.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      nama = json['nama'] as String,
      nis = json['nis']?.toString(),
      kelas = json['school_grade']?.toString(),
      kelompokId = json['kelompok_binaan_id'] as int?,
      kelompokNama = json['kelompok_binaan_nama'] as String?;

  final int id;
  final String nama;
  final String? nis;
  final String? kelas;
  final int? kelompokId;
  final String? kelompokNama;
}

class KelompokBinaanRepository {
  KelompokBinaanRepository(this._dio, {Future<Options?> Function()? sessionOptions})
    : _sessionOptions = sessionOptions;

  final Dio _dio;
  final Future<Options?> Function()? _sessionOptions;

  Future<ApiResult<T>> _request<T>(String method, String path,
    T Function(Map<String, dynamic>) parse, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
  }) async {
    ApiResult<Map<String, dynamic>> result;
    try {
      final options = await _sessionOptions?.call();
      if (_sessionOptions != null && options == null) {
        return ApiResult.failure('Sesi admin telah berubah. Silakan buka ulang halaman.', statusCode: 403);
      }
      result = ApiResponseMapper.map(await _dio.request<dynamic>(
        '$_base$path',
        data: body,
        queryParameters: query,
        options: (options ?? Options()).copyWith(method: method),
      ));
    } on DioException catch (error) {
      result = ApiResponseMapper.mapError(error);
    }
    final json = result.data;
    if (!result.ok || json == null) {
      return ApiResult.failure(
        result.statusCode == 409
            ? (json?['message'] as String? ?? 'Kelompok sudah diarsipkan. Muat ulang untuk melihat status terbaru.')
            : result.error ?? 'Permintaan gagal.',
        statusCode: result.statusCode,
        fieldErrors: result.fieldErrors,
      );
    }
    try {
      if (json['success'] != true) throw const FormatException();
      return ApiResult.success(parse(json), statusCode: result.statusCode);
    } catch (_) {
      return ApiResult.failure('Respons server tidak sesuai. Muat ulang sebelum mencoba lagi.', statusCode: result.statusCode);
    }
  }

  Future<ApiResult<Paginated<T>>> _list<T>(String path,
    T Function(Map<String, dynamic>) parse, {
    required int page, required String q, KelompokStatus? status,
  }) => _request('GET', path, (json) => Paginated(
    items: (json['data'] as List).map((item) => parse(_object(item))).toList(growable: false),
    meta: PageMeta.fromJson(_object(json['meta'])),
  ), query: {
    'page': page,
    if (q.trim().isNotEmpty) 'q': q.trim(),
    'status': ?status?.name,
  });

  Future<ApiResult<Paginated<KelompokBinaan>>> groups(int page, String q, KelompokStatus status) =>
      _list('', KelompokBinaan.fromJson, page: page, q: q, status: status);

  Future<ApiResult<Paginated<SiswaBinaan>>> anggota(int id, int page, String q) =>
      _list('/$id/anggota', SiswaBinaan.fromJson, page: page, q: q);

  Future<ApiResult<Paginated<PamongBinaan>>> pamong(int page, String q) =>
      _list('/lookup/pamong', PamongBinaan.fromJson, page: page, q: q);

  Future<ApiResult<Paginated<SiswaBinaan>>> siswa(int page, String q) =>
      _list('/lookup/siswa', SiswaBinaan.fromJson, page: page, q: q);

  Future<ApiResult<KelompokBinaan>> save({int? id, required String nama, int? pamongId}) =>
      _request(id == null ? 'POST' : 'PATCH', id == null ? '' : '/$id',
        (json) => KelompokBinaan.fromJson(_object(json['data'])),
        body: {'nama': nama, 'pamong_id': ?pamongId});

  Future<ApiResult<KelompokBinaan>> archive(int id) =>
      _request('POST', '/$id/archive', (json) => KelompokBinaan.fromJson(_object(json['data'])));

  Future<ApiResult<bool>> assign(int id, int siswaId, {int? previousGroup, int? targetPamong}) =>
      _request('PUT', '/$id/anggota', (json) {
        final data = _object(json['data']);
        if (data['kelompok_binaan_id'] != id || data['siswa_id'] != siswaId) {
          throw const FormatException();
        }
        return true;
      }, body: {
        'siswa_id': siswaId,
        'target_pamong_id': ?targetPamong,
        if (previousGroup != null) ...{'expected_group_id': previousGroup, 'confirmed': true},
      });

  Future<ApiResult<bool>> remove(int id, int siswaId) =>
      _request('DELETE', '/$id/anggota/$siswaId', (_) => true);
}
