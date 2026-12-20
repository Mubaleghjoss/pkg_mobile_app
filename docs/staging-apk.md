# Local ARM64 staging APK — never publish

**Only** `id.pkgenerus.pkgenerus_app.staging` (launcher `id.pkgenerus.pkgenerus_app.StagingActivity`), label `PKG STAGING`, banner `STAGING • Hanya akun uji`. This is the existing staging environment, not a new backend. Reject any APK with the old unsuffixed ID; never replace, downgrade or clear production. Use a dedicated approved QA device and synthetic accounts/files only. Check backend isolation and outbound suppression before login. RC baseline: mobile `0eacacf` plus local changes, matching Laravel `34d7ce6`. Record exact APK hash alongside results; never publish.

In an isolated checkout with no Google configuration, set `ANDROID_HOME`, `JAVA_HOME`, and `PKG_RELEASE_PROPERTIES` to the approved existing signing properties **path** in a dedicated PowerShell process. Stop on any failed command. Do not copy secrets.

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub --dart-define=PKG_LOCAL_QA=true --dart-define=PKG_API_BASE=http://127.0.0.1:8010
flutter test --no-pub --dart-define=PKG_STAGING=true --dart-define=PKG_API_BASE=https://staging.pkgenerus.my.id test/staging_boundary_test.dart
$env:PKG_STAGING_APK='1'
flutter build apk --no-pub --release --target-platform=android-arm64 --build-number=24 --build-name=1.6.0-staging --dart-define=PKG_STAGING=true --dart-define=PKG_API_BASE=https://staging.pkgenerus.my.id
dart tool/verify_staging.dart build/app/outputs/flutter-apk/app-release.apk
```

Keep the existing signer pin (local signed v25 candidate). Close the dedicated shell after verification. Staging sessions use flutter_secure_storage with a staging-only key and isolated application ID (backup disabled). Passwords are not persisted. Sign out before handing the device to another tester. Ordinary preferences keep a separate prefix. No WebView, browser, updater, sharing, Firebase initialization, push registration or notification channels. Transitive SDK code may remain: ML Kit discovery uses the Firebase components SPI solely for its four registrars. The private ML Kit provider uses the staging authority. CameraX metadata, Geolocator bound service and Play Services version metadata support foreground use only. Permissions: internet, camera, coarse/fine location. File picker uses user-selected documents for image/PDF uploads without storage permissions. JNI supports Android paths; PDFium renders staged material from validated, same-origin, non-redirected bytes (32 MiB limit), without share or link handlers. Video/clipboard handoff is disabled.

Static verification cannot validate runtime hardware or server behavior. After separate approval on dedicated QA hardware, check login/logout and process restart, permission denial/revocation, camera lifecycle, GPS, QR with synthetic codes, upload cancel/success with synthetic files, in-app PDF, and rejection of external/redirected URLs. Confirm no push prompts or production traffic. Do not submit real face or location data.
