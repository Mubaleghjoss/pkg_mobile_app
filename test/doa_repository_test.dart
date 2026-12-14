import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/doa/data/doa_repository.dart';

void main() {
  test('parses Laravel pagination and passes search and page', () async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.path, '/doa');
      expect(options.queryParameters['q'], 'pagi');
      expect(options.queryParameters['page'], 2);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'data': [{'id': 1, 'judul': 'Pagi', 'arab': 'دعاء', 'latin': null, 'arti': 'Doa'}],
        'current_page': 2, 'last_page': 3,
      }));
    }));
    final page = await DoaRepository(dio).list(query: 'pagi', page: 2);
    expect(page.hasNext, isTrue);
    expect(page.items.single.arti, 'Doa');
  });
  test('propagates API error', () async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      handler.resolve(Response(requestOptions: options, statusCode: 403, data: {'message': 'Forbidden'}));
    }));
    expect(() => DoaRepository(dio).delete(1), throwsA(isA<Exception>()));
  });
}
