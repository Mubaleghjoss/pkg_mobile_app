import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';

class Doa {
  const Doa({required this.id, required this.judul, required this.arab, this.latin, this.arti, this.keterangan});
  final int id;
  final String judul, arab;
  final String? latin, arti, keterangan;
  factory Doa.fromJson(Map<String, dynamic> json) => Doa(
    id: int.parse('${json['id']}'), judul: json['judul'] as String,
    arab: json['arab'] as String, latin: json['latin'] as String?,
    arti: json['arti'] as String?, keterangan: json['keterangan'] as String?,
  );
}

class DoaPage {
  const DoaPage(this.items, this.hasNext);
  final List<Doa> items;
  final bool hasNext;
}

class DoaRepository {
  DoaRepository(this.dio);
  final Dio dio;

  Future<Map<String, dynamic>> _request(Future<Response<dynamic>> Function() call) async {
    try {
      final result = ApiResponseMapper.map(await call());
      if (!result.ok) throw Exception(result.error);
      return result.data!;
    } on DioException catch (e) {
      throw Exception(ApiResponseMapper.mapError(e).error);
    }
  }

  Future<DoaPage> list({String query = '', int page = 1}) async {
    final json = await _request(() => dio.get('/doa', queryParameters: {'q': query, 'page': page}));
    final items = (json['data'] as List).map((e) => Doa.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final current = int.tryParse('${json['current_page']}') ?? page;
    final last = int.tryParse('${json['last_page']}') ?? current;
    return DoaPage(items, current < last);
  }

  Future<Doa> get(int id) async {
    final json = await _request(() => dio.get('/doa/$id'));
    return Doa.fromJson(Map<String, dynamic>.from(json['data'] as Map));
  }

  Future<void> save(Map<String, dynamic> values, {int? id}) async {
    await _request(() => id == null ? dio.post('/doa', data: values) : dio.put('/doa/$id', data: values));
  }

  Future<void> delete(int id) async { await _request(() => dio.delete('/doa/$id')); }
}
