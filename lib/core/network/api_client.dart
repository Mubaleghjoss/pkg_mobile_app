import 'package:dio/dio.dart';

import '../api_config.dart';
import '../storage/session_store.dart';
import 'api_result.dart';

/// Dipanggil ketika server menolak token (401) sehingga sesi harus dibuang.
typedef UnauthorizedCallback = void Function();

const _usedSessionKey = 'pkg.auth.usedSession';
const _expectedSessionKey = 'pkg.auth.expectedSession';
const _sessionExpiredMessage = 'Sesi berakhir. Silakan masuk kembali.';

bool _isLoginRequest(RequestOptions request) =>
    request.method.toUpperCase() == 'POST' &&
    const {'/login', '/siswa/login', '/ortu/login'}.contains(request.path);

/// Factory `Dio` terpusat untuk seluruh aplikasi.
///
/// Interceptor melakukan:
/// - menyisipkan `Authorization: Bearer <token>` dari [SessionStore];
/// - menormalkan header `Accept: application/json` (wajib agar Laravel
///   mengembalikan JSON, bukan redirect HTML ke halaman login);
/// - memanggil callback 401 hanya ketika token sesi aktif ditolak.
class ApiClientFactory {
  ApiClientFactory({
    required SessionStore sessionStore,
    UnauthorizedCallback? onUnauthorized,
    Dio? dio,
  }) : _sessionStore = sessionStore,
       _onUnauthorized = onUnauthorized,
       dio = dio ?? Dio() {
    this.dio
      ..options.baseUrl = ApiConfig.apiV1
      ..options.connectTimeout = ApiConfig.connectTimeout
      ..options.receiveTimeout = ApiConfig.receiveTimeout
      ..options.headers['Accept'] = 'application/json'
      // Semua status ditangani manual; jangan lempar exception untuk 4xx.
      ..options.validateStatus = (_) => true;

    this.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // Reject before accessing credentials, including on login requests.
          options.followRedirects = false;
          if (!ApiConfig.permits(options.uri)) {
            handler.reject(DioException.requestCancelled(
              requestOptions: options,
              reason: 'Origin API tidak diizinkan.',
            ));
            return;
          }
          options.extra.remove(_usedSessionKey);
          if (_isLoginRequest(options)) {
            options.headers.removeWhere(
              (name, _) => name.toLowerCase() == 'authorization',
            );
            handler.next(options);
            return;
          }
          final snapshot = await _sessionStore.readSnapshot();
          final expected = options.extra[_expectedSessionKey] as SessionSnapshot?;
          final session = snapshot?.session;
          final duty = RegExp(r'^/kbm/sessions/[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}/duty$').hasMatch(options.path) &&
              (ApiConfig.localQa || ApiConfig.staging);
          final body = options.data;
          final attendance = (ApiConfig.localQa || ApiConfig.staging) &&
              RegExp(r'^/kbm/attendance/[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$').hasMatch(options.path) &&
              body is Map && body['version'] is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(body['version']) &&
              (body['action'] == 'out' && body.length == 2 || body['action'] == 'correct' &&
                  body.length == 5 && ['in','out','reason'].every((k) => body[k] is String));
          final blockedGuru = session != null && session.isGuru &&
              !(options.method == 'GET' && options.path == '/me') &&
              !(options.method == 'POST' && const {'/logout', '/change-password'}.contains(options.path)) &&
              (session.mustChangePassword || !switch (options.method) {
                'POST' => options.path == '/refresh',
                'GET' => duty || ((ApiConfig.localQa || ApiConfig.staging) && const {'/kbm/reminders','/kbm/attendance'}.contains(options.path)) ||
                    options.path == '/kbm/schedule' || options.path == '/kbm/reports' ||
                    RegExp(r'^/kbm/sessions(?:/[\w-]+(?:/room)?)?$').hasMatch(options.path),
                'PUT' => attendance || (duty && options.data is Map && (options.data as Map).length == 1 &&
                    const {'in', 'out'}.contains(options.data['action'])) || RegExp(r'^/kbm/sessions/[\w-]+/(room|journal)$').hasMatch(options.path),
                _ => false,
              });
          if (blockedGuru || (expected != null && !expected.isSameSession(snapshot))) {
            handler.reject(DioException.requestCancelled(
              requestOptions: options,
              reason: 'Sesi telah berubah.',
            ));
            return;
          }
          if (snapshot != null) {
            options.headers['Authorization'] = 'Bearer ${snapshot.session.token}';
            options.extra[_usedSessionKey] = snapshot;
          }
          handler.next(options);
        },
        onResponse: (response, handler) async {
          await _handleUnauthorized(response);
          handler.next(response);
        },
        onError: (error, handler) async {
          await _handleUnauthorized(error.response);
          handler.next(error);
        },
      ),
    );
  }

  final SessionStore _sessionStore;
  final UnauthorizedCallback? _onUnauthorized;
  final Dio dio;

  static SessionSnapshot? sessionUsedBy(Response<dynamic> response) =>
      response.requestOptions.extra[_usedSessionKey] as SessionSnapshot?;

  /// Pakai hanya bila endpoint bergantung pada aktor sesi yang telah dibaca.
  static Options requireSession(SessionSnapshot expected) =>
      Options(extra: {_expectedSessionKey: expected});

  Future<void> _handleUnauthorized(Response<dynamic>? response) async {
    if (response == null || response.statusCode != 401) return;
    final snapshot = sessionUsedBy(response);
    if (snapshot == null) return;
    try {
      await _sessionStore.clearIfCurrent(snapshot, onCleared: _onUnauthorized);
    } catch (_) {
      // Tetap teruskan respons asli bila callback gagal (mis. provider dispose).
    }
  }
}

/// Helper konversi `Response`/`DioException` menjadi [ApiResult].
class ApiResponseMapper {
  const ApiResponseMapper._();

  static ApiResult<Map<String, dynamic>> map(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    final body = response.data;
    final map = body is Map
        ? body.map((k, v) => MapEntry('$k', v))
        : <String, dynamic>{'data': body};

    if (status >= 200 && status < 300) {
      return ApiResult.success(map, statusCode: status);
    }

    return ApiResult.failure(
      _messageOf(map, status, response.requestOptions),
      statusCode: status,
      fieldErrors: _fieldErrorsOf(map),
    );
  }

  static ApiResult<Map<String, dynamic>> mapError(Object error) {
    if (error is DioException) {
      final response = error.response;
      if (response != null) return map(response);
      return ApiResult.failure(switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          'Koneksi ke server timeout. Periksa jaringan atau alamat server.',
        DioExceptionType.connectionError =>
          'Tidak dapat menghubungi server (${ApiConfig.baseUrl}).',
        _ => error.message ?? 'Kesalahan jaringan.',
      });
    }
    return ApiResult.failure('$error');
  }

  static String _messageOf(
    Map<String, dynamic> map,
    int status,
    RequestOptions request,
  ) {
    if (status == 401) {
      if (!_isLoginRequest(request)) return _sessionExpiredMessage;
      return request.path == '/siswa/login'
          ? 'NIS atau kata sandi salah.'
          : 'Username atau kata sandi salah.';
    }

    if (status == 422) {
      final errors = _fieldErrorsOf(map);
      if (errors != null && errors.isNotEmpty) {
        return errors.entries
            .expand(
              (entry) => entry.value.map(
                (pesan) => _terjemahkanValidasi(entry.key, pesan),
              ),
            )
            .join(' ');
      }
      return 'Data yang dikirim tidak valid.';
    }

    final raw = map['message'] ?? map['error'];
    if (raw is String && raw.isNotEmpty) return raw;
    return switch (status) {
      403 => 'Akun Anda tidak punya izin untuk data ini.',
      404 => 'Data tidak ditemukan.',
      429 => 'Terlalu banyak percobaan. Coba lagi beberapa saat.',
      _ => 'Server mengembalikan HTTP $status.',
    };
  }

  static String _terjemahkanValidasi(String field, String pesan) {
    final label = field
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (kata) => kata.toLowerCase() == 'nis'
              ? 'NIS'
              : '${kata[0].toUpperCase()}${kata.substring(1)}',
        )
        .join(' ');
    final required = RegExp(
      r'^The .+ field is required\.?$',
      caseSensitive: false,
    );
    if (required.hasMatch(pesan)) return '$label wajib diisi.';
    if (pesan.toLowerCase() == 'validation failed') {
      return '$label tidak valid.';
    }
    // Pesan lain tetap diberi nama field agar pengguna tahu input yang salah.
    return '$label: $pesan';
  }

  static Map<String, List<String>>? _fieldErrorsOf(Map<String, dynamic> map) {
    final errors = map['errors'];
    if (errors is! Map) return null;
    return errors.map(
      (key, value) => MapEntry(
        '$key',
        value is List
            ? value.map((e) => '$e').toList(growable: false)
            : <String>['$value'],
      ),
    );
  }
}
