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
  require(info.contains("package: name='id.pkgenerus.pkgenerus_app.staging' versionCode='24' versionName='1.6.0-staging'") &&
      info.contains("application-label:'PKG STAGING'") &&
      info.contains("native-code: 'arm64-v8a'") && !info.contains('application-debuggable'), 'Unexpected APK identity');
  final xml = await inspect('aapt.exe', ['dump', 'xmltree', apk.path, 'AndroidManifest.xml']);
  const activity = 'id.pkgenerus.pkgenerus_app.StagingActivity';
  const authority = 'id.pkgenerus.pkgenerus_app.staging.mlkitinitprovider';
  final components = {
    activity: 'activity',
    'com.google.mlkit.common.internal.MlKitInitProvider': 'provider',
    'com.google.mlkit.common.internal.MlKitComponentDiscoveryService': 'service',
    'androidx.camera.core.impl.MetadataHolderService': 'service',
    'com.baseflow.geolocator.GeolocatorLocationService': 'service',
  };
  final permissions = {'INTERNET', 'CAMERA', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'};
  for (final block in xml.split('E: ')) {
    final tag = block.split(' ').first;
    if (tag.startsWith('uses-permission')) {
      final permission = RegExp(r'"android\.permission\.(\w+)"').firstMatch(block)?.group(1);
      require(tag == 'uses-permission' && permissions.remove(permission), 'Unexpected permission: $permission');
    }
    if (!{'provider', 'activity', 'service', 'receiver', 'activity-alias'}.contains(tag)) continue;
    final name = RegExp(r'android:name[^=]*="([^"]+)"').firstMatch(block)?.group(1);
    require(components.remove(name) == tag, 'Unexpected component $name');
    final exported = RegExp(r'android:exported.*?\(type 0x12\)(0x\w+)').firstMatch(block)?.group(1);
    require(exported == (name == activity ? '0xffffffff' : '0x0'), 'Unsafe export: $name');
    if (tag == 'provider') require(block.contains('"$authority"'), 'Unsafe authority');
  }
  require(components.isEmpty && permissions.isEmpty &&
      info.contains("launchable-activity: name='$activity'") &&
      !RegExp(r'firebase(?!\.components[.:])|c2dm|grantUriPermissions|REQUEST_INSTALL_PACKAGES|PkgApplication|MainActivity', caseSensitive: false).hasMatch(xml),
      'Unexpected manifest or missing components/permissions: $components $permissions');
  for (final attribute in ['allowBackup', 'usesCleartextTraffic']) {
    require(RegExp('android:$attribute' r'.*?\(type 0x12\)0x0').hasMatch(xml), 'Unsafe $attribute');
  }
  for (final marker in ['com.google.android.gms.version', r'Camera2Config$DefaultProvider', 'CommonComponentRegistrar',
      'VisionCommonRegistrar', 'BarcodeRegistrar', 'FaceRegistrar']) {
    require(xml.contains(marker), 'Missing plugin metadata: $marker');
  }
  final resources = await inspect('aapt.exe', ['dump', 'resources', apk.path]);
  require(!RegExp('google_app_id|google_api_key|gcm_defaultSenderId|google_storage_bucket').hasMatch(resources), 'Google service configuration present');
  final bytes = await apk.readAsBytes();
  final zip = ZipDecoder().decodeBytes(bytes, verify: true);
  require(!zip.any((e) => e.name.startsWith('lib/') && !e.name.startsWith('lib/arm64-v8a/')), 'Unexpected ABI');
  for (final library in ['pdfium', 'barhopper', 'face_detector']) {
    require(zip.files.any((e) => e.name.startsWith('lib/arm64-v8a/') && e.name.contains(library)),
        'Missing native library: $library');
  }
  final app = latin1.decode(zip.findFile('lib/arm64-v8a/libapp.so')!.content);
  require(app.contains('https://staging.pkgenerus.my.id'), 'Wrong AOT base');
  final prod = RegExp(r'https?://(?:www\.)?pkgenerus\.my\.id', caseSensitive: false);
  for (final file in zip.files.where((e) => e.isFile)) {
    require(!prod.hasMatch(latin1.decode(file.content)), 'Production URL in ${file.name}');
  }
  stdout.writeln('Launcher $activity; scoped ML Kit authority and four permissions verified');
  stdout.writeln('${apk.absolute.path} ${bytes.length} bytes SHA256 ${sha256.convert(bytes)}');
  stdout.writeln('Verified staging package, signer, manifest, ABI, resources and AOT base');
}
