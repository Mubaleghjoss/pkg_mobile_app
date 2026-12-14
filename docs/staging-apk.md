# Local ARM64 staging APK — never publish

Same app ID and release key: **not side by side**. 24 can replace 20 and can be replaced by 25; it cannot normally replace 25. Never force a downgrade. Use a disposable QA device without production data or prior push registration, only after approval. Never use personal credentials. Revoke any previous registration/session separately before switching environments; this APK does not contact production to revoke them. Play services may retain or proxy notifications independently of app components. Clear data only with separate approval. Verify backend isolation, disabled outbound delivery and Laravel SHA before login.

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

Signer pin from local signed v25 candidate. Staging uses in-memory auth, a separate preferences prefix, and only the preferences plugin. No WebView, browser, update, Firebase registration, native notification or file-sharing channels. Native-dependent features (including camera, location and pickers) are unavailable. The merged APK also declares legacy storage/phone permissions from dependencies; do not grant. Static checks are not runtime smoke tests. Close the dedicated shell after verification.
