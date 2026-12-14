import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pkgenerus_app/features/app_update/data/app_update_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pkgenerus/update');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64', '../arm64-v8a', null]) {
    test('HEAD and download URI for preferred ABI $abi', () async {
      if (abi != null) {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'preferredAbi');
          return abi;
        });
      }
      final base = AppUpdateRepository.downloadUri;
      final arm = abi == 'arm64-v8a' || abi == 'armeabi-v7a';
      final expected = arm ? base.replace(queryParameters: {'abi': abi}) : base;
      final dio = Dio();
      String? selected = arm ? abi : 'universal';
      var hash = 'a' * 64;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        expect(options.method, 'HEAD');
        expect(options.uri, expected);
        expect(options.followRedirects, isFalse);
        handler.resolve(Response<dynamic>(
          requestOptions: options,
          statusCode: 200,
          headers: Headers.fromMap({
            'content-disposition': ['attachment; filename=pkgenerus-1.5.3-20.apk'],
            'content-length': ['123'],
            'x-apk-sha256': [hash],
            if (selected case final String value) 'x-apk-abi': [value],
          }),
        ));
      }));
      final repo = AppUpdateRepository(dio: dio);
      expect((await repo.latest())?.downloadUrl, expected);
      selected = 'universal';
      expect((await repo.latest())?.downloadUrl, base);
      selected = 'x86';
      expect(await repo.latest(), isNull);
      selected = null;
      expect((await repo.latest())?.versionCode, 20);
      hash = 'invalid';
      expect(await repo.latest(), isNull);
    });
  }
}
