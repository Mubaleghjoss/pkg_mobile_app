package id.pkgenerus.pkgenerus_app;

import android.os.Build;
import android.view.View;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin;

public final class StagingActivity extends FlutterActivity {
    @Override public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        // Deliberately bypass GeneratedPluginRegistrant and production method channels.
        engine.getPlugins().add(new SharedPreferencesPlugin());
        engine.getPlugins().add(new com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin());
        engine.getPlugins().add(new io.flutter.plugins.flutter_plugin_android_lifecycle.FlutterAndroidLifecyclePlugin());
        engine.getPlugins().add(new io.flutter.plugins.camerax.CameraAndroidCameraxPlugin());
        engine.getPlugins().add(new com.baseflow.geolocator.GeolocatorPlugin());
        engine.getPlugins().add(new com.mr.flutter.plugin.filepicker.FilePickerPlugin());
        engine.getPlugins().add(new com.google_mlkit_commons.GoogleMlKitCommonsPlugin());
        engine.getPlugins().add(new com.google_mlkit_face_detection.GoogleMlKitFaceDetectionPlugin());
        engine.getPlugins().add(new dev.steenbakker.mobile_scanner.MobileScannerPlugin());
        // path_provider_android uses JNI; pdfrx loads PDFium via native assets.
        engine.getPlugins().add(new com.github.dart_lang.jni.JniPlugin());
        engine.getPlugins().add(new com.github.dart_lang.jni_flutter.JniFlutterPlugin());
        if (Build.VERSION.SDK_INT >= 26) {
            getWindow().getDecorView().setImportantForAutofill(
                View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        }
    }

    @Override public String getInitialRoute() { return "/"; }
    @Override public String getDartEntrypointFunctionName() { return "main"; }
}
