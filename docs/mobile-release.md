# Mobile APK release operations

The workflow is `.github/workflows/android-release.yml`. A push to `main` builds and retains a signed APK artifact only; it **never deploys**. The APK is named `pkgenerus-<versionName>-<versionCode>.apk` and uses `PKG_API_BASE=https://pkgenerus.my.id`.

## Prepare a release

1. Update `version:` in `pubspec.yaml` using `versionName+versionCode` syntax, for example `1.5.1+16`. Keep application ID `id.pkgenerus.pkgenerus_app`. The workflow rejects version codes at or below the currently released code 15; each release code must increase.
2. Continue using the established production signing keystore. Never commit or replace it casually. If a signing key must be rotated, coordinate the Android distribution/update process first and update the GitHub secrets through an approved procedure.
3. Merge/push to `main`. Download and test the artifact from the successful **Android release APK** workflow run. This is artifact-only.

For 1.6.0+25 and later the workflow requires `FIREBASE_ANDROID_JSON` (raw Android client `google-services.json`, not Base64) unless a reviewed Android configuration is already present in checkout. The build checks the Android package. Confirm the Firebase project matches the server FCM project; never use a service account here. Test with a separate staging Firebase project and matching Android client before production. The push activation and migration guide is `docs/NOTIFICATIONS.md` in Laravel.

Required signing secret names:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

## Explicit production deployment

After artifact review and approval, manually run **Android release APK** from GitHub Actions (`workflow_dispatch`) and explicitly set `deploy_production` to `true`. Deployment is additionally protected by the GitHub `production` environment; configure required reviewers/approval there. Leaving the input false only builds an artifact.

Deployment secret names:

- `DEPLOY_HOST`
- `DEPLOY_USER`
- `DEPLOY_SSH_KEY`
- `DEPLOY_KNOWN_HOSTS` (base64-encoded known_hosts content)
- `DEPLOY_PORT`

Provision these with approved values; do not guess them. The account must be non-root, host-key verification remains strict, and it needs only the minimum write/rename permissions in:

`/var/www/pkgenerus.my.id/shared/storage/app/private/app-releases/`

The Linux server needs Bash, flock, GNU coreutils and unzip. Keep this directory outside the web root, writable only by the trusted publisher, readable by PHP. Ensure new subdirectories are traversable by PHP. Disable proxy/CDN caching and compression for `/download_app/apk` including query strings, HEAD and errors. Do not rewrite or drop query parameters.

## Local builds (PowerShell, after configuring signing and dependencies)

```powershell
cd E:/hermes/pkgenerus_app
E:/hermes/tools/flutter/bin/flutter.bat build apk --no-pub --release --dart-define=PKG_API_BASE=https://pkgenerus.my.id
# Save build/app/outputs/flutter-apk/app-release.apk outside build/ before continuing.
E:/hermes/tools/flutter/bin/flutter.bat build apk --no-pub --release --split-per-abi --target-platform=android-arm,android-arm64 --dart-define=PKG_API_BASE=https://pkgenerus.my.id
```

Do not change pubspec between builds. Android gradle.properties disables Flutter's 1000 × ABI version offset. Prefer the verified Linux CI equivalent from a clean checkout with dependencies and signing prepared, no existing dist/: `bash tool/release-apks.sh pkgenerus-1.5.3-20.apk` (substitute actual version). Checks ZIP, application ID, exact name/code, native libraries and matching valid signer certificates. Compare signer SHA-256 with a trusted previous release before approval. Never publish raw Flutter output directly.

## Publication, verification and recovery

Roll out Laravel first. Only canonical root `pkgenerus-<versionName>-<versionCode>.apk` files are universal release markers; check existing names before rollout. The artifact also contains `arm64-v8a/` and `armeabi-v7a/`, each with the **same basename**, plus `.sha256` (hex only) and `.size` sidecars per APK. Never flatten this tree. Deployment stages and rechecks all three, locks publication, rejects codes not higher than existing root releases, then renames ARM files with checksum sidecars before committing universal last. Incomplete future variants are ignored. Preserve previous releases. Remove a faulty variant from its ABI directory to force universal fallback; fix a bad installed release by shipping a higher code, not by replacing the same code.

Check HEAD and GET on staging for `/download_app/apk`, `?abi=arm64-v8a`, `?abi=armeabi-v7a`, `?abi=x86_64`. Compare X-Apk-Abi, X-Apk-Sha256, Content-Length and filename with actual bytes and signed artifact. No query, unknown ABI, missing/unverified split and web first installs must get universal. Old hosts ignore the query. A release change between HEAD and GET fails size/hash verification; retry from a fresh check. Test upgrade from existing universal to both matching ARM packages and back to a newer universal on physical devices.

```powershell
cd E:/hermes/pkgenerus_app
E:/hermes/tools/flutter/bin/flutter.bat test --no-pub --reporter expanded test/app_release_test.dart test/apk_selection_test.dart
cd E:/hermes/pkgenerus
E:/hermes/tools/php82/php.exe vendor/bin/phpunit --no-configuration --bootstrap vendor/autoload.php --do-not-cache-result tests/Unit/ApkSelectionTest.php
```
