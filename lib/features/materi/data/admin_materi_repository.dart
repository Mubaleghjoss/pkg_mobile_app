import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import 'materi.dart';

/// Metadata is allowlisted separately from multipart PDF uploads.
class AdminMateriRepository {
  AdminMateriRepository(this.dio);
  final Dio dio;

  Future<Map<String, dynamic>> _request(Future<Response<dynamic>> Function() call) async {
    try {
      final result = ApiResponseMapper.map(await call());
      if (!result.ok || result.data == null) {
        throw Exception(result.error ?? 'Permintaan gagal');
      }
      return result.data!;
    } on DioException catch (e) {
      throw Exception(ApiResponseMapper.mapError(e).error ?? 'Permintaan gagal');
    }
  }

  Future<List<MateriFolder>> folders() async {
    final json = await _request(() => dio.get('/admin/materi/folders'));
    return (json['data'] as List).map((e) => MateriFolder.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<AdminMateriPage> list({int page = 1, int? folderId, String? group}) async {
    final json = await _request(() => dio.get('/admin/materi', queryParameters: {
      'page': page, 'per_page': 50, 'folder_id': ?folderId, 'group': ?group,
    }));
    return AdminMateriPage(
      (json['data'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(),
      (int.tryParse('${json['current_page']}') ?? page) < (int.tryParse('${json['last_page']}') ?? page),
    );
  }

  Future<Map<String, dynamic>> detail(int id) async {
    final json = await _request(() => dio.get('/admin/materi/$id'));
    return Map<String, dynamic>.from(json['data'] as Map);
  }

  Future<void> saveFolder(Map<String, dynamic> values, {int? id}) async {
    final safe = _only(values, const {'name', 'parent_id', 'description', 'sort_order', 'is_active'});
    await _request(() => id == null ? dio.post('/admin/materi/folders', data: safe) : dio.put('/admin/materi/folders/$id', data: safe));
  }

  Future<void> deleteFolder(int id) async {
    await _request(() => dio.delete('/admin/materi/folders/$id'));
  }

  Future<void> replacePdf(int id, MultipartFile pdf) async {
    await _request(() => dio.post('/admin/materi/$id/pdf', data: FormData.fromMap({'pdf': pdf.clone()})));
  }

  Future<void> saveMateri(Map<String, dynamic> values, {int? id, MultipartFile? pdf}) async {
    final safe = _only(values, const {'judul', 'materi_folder_id', 'deskripsi', 'bulan', 'calendar_date', 'is_active', 'video_url'});
    if (pdf != null) {
      if (id != null) throw ArgumentError('Gunakan replacePdf.');
      final form = FormData.fromMap({...safe, 'is_active': '0', 'pdf': pdf.clone()});
      await _request(() => dio.post('/admin/materi', data: form));
      return;
    }
    await _request(() => id == null ? dio.post('/admin/materi', data: safe) : dio.put('/admin/materi/$id', data: safe));
  }

  Future<void> deactivateMateri(int id) async {
    await _request(() => dio.delete('/admin/materi/$id'));
  }

  static Map<String, dynamic> _only(Map<String, dynamic> values, Set<String> allowed) =>
      Map.fromEntries(values.entries.where((e) => allowed.contains(e.key)));
}

class AdminMateriPage {
  const AdminMateriPage(this.items, this.hasNext);
  final List<Map<String, dynamic>> items;
  final bool hasNext;
}

/// IDs within a group root, including empty folders and arbitrarily deep children.
Set<int> materiGroupFolderIds(List<MateriFolder> folders, String group) {
  final ids = folders.where((f) => f.parentId == null && f.name == group).map((f) => f.id).toSet();
  if (ids.length != 1) return <int>{};
  var count = -1;
  while (count != ids.length) {
    count = ids.length;
    ids.addAll(folders.where((f) => ids.contains(f.parentId)).map((f) => f.id));
  }
  return ids;
}
