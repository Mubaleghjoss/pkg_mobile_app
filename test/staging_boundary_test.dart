import 'package:dio/dio.dart';
import 'package:pkgenerus_app/features/materi/presentation/materi_pdf_reader_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pkgenerus_app/app/providers.dart';
import 'package:pkgenerus_app/core/api_config.dart';
import 'package:pkgenerus_app/core/network/api_client.dart';
import 'package:pkgenerus_app/core/notifications/local_notifications.dart';
import 'package:pkgenerus_app/core/storage/session_store.dart';
import 'package:pkgenerus_app/features/app_update/data/app_update_repository.dart';

void main() {
  test('origin check runs before transport and blocks redirects', () async {
    final dio = ApiClientFactory(sessionStore: MemorySessionStore()).dio;
    addTearDown(dio.close);
    final seen = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      seen.add(options);
      handler.resolve(Response(requestOptions: options, statusCode: 307));
    }));
    for (final url in [
      'https://pkgenerus.my.id/api/v1/login',
      'http://staging.pkgenerus.my.id/',
      'https://staging.pkgenerus.my.id.invalid/',
      'https://staging.pkgenerus.my.id:444/',
      'https://staging.pkgenerus.my.id@other.invalid/',
      if (!ApiConfig.staging) ApiConfig.stagingOrigin,
    ]) {
      await expectLater(dio.post<void>(url), throwsA(isA<DioException>()));
    }
    expect(seen, isEmpty);
    await dio.post<void>('/login', options: Options(followRedirects: true));
    expect(seen.single.followRedirects, isFalse);
    expect(seen.single.uri.origin, ApiConfig.baseUrl);
  });

  if (ApiConfig.staging) {
    test('material PDF validates raw origin and refuses redirects and HTML', () async {
      final dio = ApiClientFactory(sessionStore: MemorySessionStore()).dio;
      addTearDown(dio.close);
      final seen = <RequestOptions>[];
      var status = 302;
      var text = '%PDF-1.7';
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        seen.add(options);
        handler.resolve(Response<ResponseBody>(requestOptions: options,
          statusCode: status, data: ResponseBody.fromString(text, status)));
      }));
      for (final url in [
        '', '//other.invalid/file', 'https://pkgenerus.my.id/x.pdf',
        'http://localhost/file', 'https://user@staging.pkgenerus.my.id/x',
        'https://staging.pkgenerus.my.id:444/x', 'file:///x', 'javascript:x',
      ]) {
        expect(materiShareUrl(url), isEmpty);
        await expectLater(loadStagingPdf(dio, url, CancelToken()), throwsFormatException);
      }
      expect(seen, isEmpty);
      const path = '/storage/example.pdf';
      await expectLater(loadStagingPdf(dio, path, CancelToken()), throwsFormatException);
      expect(seen.single.uri.toString(), '${ApiConfig.stagingOrigin}$path');
      expect(seen.single.followRedirects, isFalse);
      status = 200;
      expect(await loadStagingPdf(dio, materiShareUrl(path), CancelToken()), text.codeUnits);
      text = '<html>';
      await expectLater(loadStagingPdf(dio, path, CancelToken()), throwsFormatException);
    });
    test('staging persists only its own secure session until logout', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      const guru = AuthSession(token: 'synthetic', expiresAt: null,
          username: 'uji', role: 'guru', permissions: []);
      final first = ProviderContainer();
      await first.read(sessionStoreProvider).write(guru);
      first.dispose();
      expect(await SecureSessionStore().read(), isNull);
      final reopened = ProviderContainer();
      addTearDown(reopened.dispose);
      final store = reopened.read(sessionStoreProvider);
      expect((await store.read())?.toJson(), guru.toJson());
      await store.clear();
      final afterLogout = ProviderContainer();
      addTearDown(afterLogout.dispose);
      expect(await afterLogout.read(sessionStoreProvider).read(), isNull);
    });
    test('staging disables notifications and updater', () async {
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      expect(ApiConfig.baseUrl, 'https://staging.pkgenerus.my.id');
      expect(scope.read(sessionStoreProvider), isA<SecureSessionStore>());
      expect(scope.read(notifikasiLokalProvider), isA<NotifikasiLokalNoop>());
      expect(await AppUpdateRepository().latest(), isNull);
    });
  }
}
