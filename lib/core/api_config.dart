import 'package:flutter/foundation.dart' show kDebugMode;

/// Konfigurasi endpoint backend Laravel PKGenerus.
///
/// Backend TIDAK diubah: Flutter hanya konsumen API v1 (Sanctum bearer token).
/// Override saat run/build:
///   flutter run --dart-define=PKG_API_BASE=http://10.0.2.2:8010
class ApiConfig {
  /// Base URL backend.
  ///
  /// Default 127.0.0.1:8010 = `php artisan serve` di laptop.
  /// Untuk emulator Android pakai 10.0.2.2 (alias host dari dalam emulator).
  /// Untuk HP fisik pakai IP LAN laptop + `artisan serve --host=0.0.0.0`.
  static const staging = bool.fromEnvironment('PKG_STAGING');
  static const stagingOrigin = 'https://staging.pkgenerus.my.id';
  static bool get validEnvironment => staging
      ? baseUrl == stagingOrigin && !usbQa && !localQa
      : Uri.tryParse(baseUrl)?.host != Uri.parse(stagingOrigin).host;

  static bool permits(Uri uri) {
    final base = Uri.tryParse(baseUrl);
    return validEnvironment && base != null && uri.userInfo.isEmpty &&
        (uri.scheme == 'https' || (!staging && uri.scheme == 'http')) &&
        uri.scheme == base.scheme && uri.host == base.host && uri.port == base.port;
  }

  // Validate before any production share-URL rewriting or Dio path joining.
  static Uri? stagingMediaUri(String raw) {
    if (!staging || raw.isEmpty || raw.startsWith('//') ||
        RegExp(r'[\s\\\x00-\x1f]').hasMatch(raw)) {
      return null;
    }
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.path.isEmpty || parsed.hasFragment ||
        (parsed.hasScheme && !parsed.hasAuthority)) {
      return null;
    }
    final uri = Uri.parse(stagingOrigin).resolveUri(parsed);
    return permits(uri) ? uri : null;
  }

  static const usbQa = kDebugMode && bool.fromEnvironment('PKG_USB_QA');
  static const String baseUrl = usbQa ? 'http://127.0.0.1:18760' : String.fromEnvironment(
    'PKG_API_BASE',
    defaultValue: 'http://127.0.0.1:8010',
  );

  /// Skip push and production update checks for offline emulator QA only.
  static const localQa = kDebugMode && bool.fromEnvironment('PKG_LOCAL_QA');

  static String get apiV1 => '$baseUrl/api/v1';

  /// URL absolut untuk halaman WEB server (bukan API), mis. `/siswa/chat`
  /// atau `/mobile-bridge/<token>`.
  ///
  /// Selalu memakai [baseUrl] aplikasi, bukan `APP_URL` server: alamat yang
  /// terjangkau perangkat (IP LAN / 10.0.2.2) belum tentu sama dengan yang
  /// dikonfigurasi di server.
  static String webUrl(String path) {
    if (staging) return stagingMediaUri(path)?.toString() ?? '';
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return '$baseUrl/${path.replaceFirst(RegExp(r'^/+'), '')}';
  }

  /// Timeout koneksi/terima. Backend lokal cepat, produksi shared hosting lambat.
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);

  /// Sanctum token dibuat dengan masa berlaku 7 hari oleh AuthController.
  /// Refresh proaktif bila sisa umur token di bawah ambang ini.
  static const Duration refreshThreshold = Duration(days: 1);
}
