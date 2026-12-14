import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_result.dart';
import '../../../core/network/paginated.dart';

class MasterTugas {
  MasterTugas.fromJson(Map<String, dynamic> json)
    : id = json['id'] as int,
      nama = json['nama'] as String,
      karakterLuhurId = json['karakter_luhur_id'] as int?,
      karakterLabel = switch (json['karakter_luhur']) {
        {'nomor': final int number, 'nama': final String name} => '$number. $name',
        _ => null,
      },
      status = json['status'] as String?,
      deskripsi = json['deskripsi'] as String?,
      kategori = json['kategori'] as String,
      poin = json['poin'] as int,
      isActive = _flag(json['is_active']),
      tanggalMulai = json['tanggal_mulai'] as String?,
      tanggalSelesai = json['tanggal_selesai'] as String?,
      jenisPenyelesaian = json['jenis_penyelesaian'] as String,
      targetKlik = json['target_klik'] as int?,
      targetTeks = json['target_teks'] as String?,
      allowsPhotoProof = _flag(json['allows_photo_proof']),
      allowsVoiceNoteProof = _flag(json['allows_voice_note_proof']),
      proofRequirement = json['proof_requirement'] as String?,
      photoProofInstruction = json['photo_proof_instruction'] as String?,
      voiceNoteInstruction = json['voice_note_instruction'] as String?,
      photoProofBonusPoints = json['photo_proof_bonus_points'] as int?,
      voiceNoteBonusPoints = json['voice_note_bonus_points'] as int?,
      voiceNoteMaxSeconds = json['voice_note_max_seconds'] as int?;

  final int id;
  final String nama;
  final int? karakterLuhurId;
  final String? karakterLabel;
  final String? status;
  final String? deskripsi;
  final String kategori;
  final int poin;
  final bool isActive;
  final String? tanggalMulai;
  final String? tanggalSelesai;
  final String jenisPenyelesaian;
  final int? targetKlik;
  final String? targetTeks;
  final bool allowsPhotoProof;
  final bool allowsVoiceNoteProof;
  final String? proofRequirement;
  final String? photoProofInstruction;
  final String? voiceNoteInstruction;
  final int? photoProofBonusPoints;
  final int? voiceNoteBonusPoints;
  final int? voiceNoteMaxSeconds;

  static bool _flag(Object? value) => value == true || value == 1;
}

class MasterTugasRepository {
  MasterTugasRepository(this._dio);

  static const _path = '/admin/tugas-pkg/master';
  final Dio _dio;

  Future<ApiResult<Paginated<MasterTugas>>> list({
    int page = 1,
    String status = 'all',
  }) => _request(
    () => _dio.get<dynamic>(_path, queryParameters: {
      'page': page,
      if (status != 'all') 'status': status,
    }),
    (body) {
      final items = (body['data'] as List<dynamic>)
          .map((entry) => MasterTugas.fromJson(entry as Map<String, dynamic>))
          .toList(growable: false);
      return Paginated(
        items: items,
        meta: PageMeta.fromJson(body['meta'] as Map<String, dynamic>),
      );
    },
  );

  Future<ApiResult<MasterTugas>> create(Map<String, dynamic> payload) => _request(
    () => _dio.post<dynamic>(_path, data: payload),
    (body) => MasterTugas.fromJson(body['data'] as Map<String, dynamic>),
  );

  Future<ApiResult<MasterTugas>> updateDetails(
    int taskId,
    Map<String, dynamic> payload,
  ) => _request(
    () => _dio.patch<dynamic>('$_path/$taskId/details', data: payload),
    (body) => MasterTugas.fromJson(body['data'] as Map<String, dynamic>),
  );

  Future<ApiResult<MasterTugas>> updateKarakterLink(
    int taskId,
    int? catalogId,
  ) => _request(
    () => _dio.patch<dynamic>(
      '$_path/$taskId',
      data: {'karakter_luhur_id': catalogId},
    ),
    (body) => MasterTugas.fromJson(body['data'] as Map<String, dynamic>),
  );

  Future<ApiResult<T>> _request<T>(
    Future<Response<dynamic>> Function() send,
    T Function(Map<String, dynamic>) decode,
  ) async {
    final ApiResult<Map<String, dynamic>> response;
    try {
      response = ApiResponseMapper.map(await send());
    } on DioException catch (error) {
      return _failure(ApiResponseMapper.mapError(error));
    }
    if (!response.ok) return _failure(response);
    try {
      return ApiResult.success(
        decode(response.data!),
        statusCode: response.statusCode,
      );
    } on TypeError {
      return ApiResult.failure(
        'Format respons Master Tugas tidak valid.',
        statusCode: response.statusCode,
      );
    }
  }

  ApiResult<T> _failure<T>(ApiResult<Map<String, dynamic>> result) =>
      ApiResult.failure(
        result.error ?? 'Permintaan Master Tugas gagal.',
        statusCode: result.statusCode,
        fieldErrors: result.fieldErrors,
      );
}
