import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';

void main() {
  Response<dynamic> respons(
    int status,
    Map<String, dynamic> data, {
    String path = '/login',
    String method = 'POST',
  }) => Response(
    requestOptions: RequestOptions(path: path, method: method),
    statusCode: status,
    data: data,
  );

  test('422 menerjemahkan galat validasi dan menyebut nama field', () {
    final hasil = ApiResponseMapper.map(
      respons(422, {
        'message': 'Validation failed',
        'errors': {
          'nis': ['The nis field is required.'],
        },
      }),
    );

    expect(hasil.error, contains('NIS'));
    expect(hasil.error, contains('wajib diisi'));
    expect(hasil.error, isNot(contains('Validation failed')));
  });

  test('422 tanpa errors memakai pesan fallback bahasa Indonesia', () {
    final hasil = ApiResponseMapper.map(
      respons(422, {'message': 'Validation failed'}),
    );

    expect(hasil.error, 'Data yang dikirim tidak valid.');
  });

  test('401 request terproteksi memakai pesan sesi berakhir', () {
    final hasil = ApiResponseMapper.map(
      respons(401, {'message': 'Unauthenticated.'}, path: '/me', method: 'GET'),
    );

    expect(hasil.error, 'Sesi berakhir. Silakan masuk kembali.');
  });
}
