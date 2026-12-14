import 'dart:convert';
import 'dart:io';

// Already pinned by the Flutter lockfile; verification only.
// ignore: depend_on_referenced_packages
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

void require(bool ok, String reason) {
  if (!ok) throw StateError(reason);
}

Future<void> main(List<String> args) async {
  final apk = File(args.single);
  final tools = '${Platform.environment['ANDROID_HOME']}/build-tools/36.0.0';
  Future<String> inspect(String tool, List<String> flags) async {
    final result = await Process.run('$tools/$tool', flags, runInShell: true);
    require(result.exitCode == 0, '$tool failed');
    return result.stdout as String;
  }

  final cert = await inspect('apksigner.bat', ['verify', '--verbose', '--print-certs', apk.path]);
  const expected = 'a58295df5e2f135eb33dde375c0617576062c0c69a4b3023b7af030d7c73e271';
  require(cert.contains('Signer #1 certificate SHA-256 digest: $expected') &&
      cert.contains('Number of signers: 1'), 'Unexpected signer');
  final info = await inspect('aapt.exe', ['dump', 'badging', apk.path]);
  require(info.contains("package: name='id.pkgenerus.pkgenerus_app' versionCode='24' versionName='1.6.0-staging'") &&
      info.contains("application-label:'PKG STAGING'") &&
      info.contains("native-code: 'arm64-v8a'") && !info.contains('application-debuggable'), 'Unexpected APK identity');
  final xml = await inspect('aapt.exe', ['dump', 'xmltree', apk.path, 'AndroidManifest.xml']);
  require(xml.contains('id.pkgenerus.pkgenerus_app.StagingActivity') &&
      !RegExp(r'E: (provider|receiver|service|activity-alias)|firebase|c2dm|REQUEST_INSTALL_PACKAGES|PkgApplication|MainActivity', caseSensitive: false).hasMatch(xml) &&
      RegExp('E: activity ').allMatches(xml).length == 1, 'Unexpected manifest components');
  final resources = await inspect('aapt.exe', ['dump', 'resources', apk.path]);
  require(!RegExp('google_app_id|google_api_key|gcm_defaultSenderId|google_storage_bucket').hasMatch(resources), 'Google service configuration present');
  final bytes = await apk.readAsBytes();
  final zip = ZipDecoder().decodeBytes(bytes, verify: true);
  require(!zip.any((e) => e.name.startsWith('lib/') && !e.name.startsWith('lib/arm64-v8a/')), 'Unexpected ABI');
  final app = latin1.decode(zip.findFile('lib/arm64-v8a/libapp.so')!.content);
  require(app.contains('https://staging.pkgenerus.my.id') && !app.contains('https://pkgenerus.my.id'), 'Wrong AOT base');
  stdout.writeln('${apk.absolute.path} ${bytes.length} bytes SHA256 ${sha256.convert(bytes)}');
  stdout.writeln('Verified staging package, signer, manifest, ABI, resources and AOT base');
}
