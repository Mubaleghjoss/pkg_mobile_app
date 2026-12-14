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
        if (Build.VERSION.SDK_INT >= 26) {
            getWindow().getDecorView().setImportantForAutofill(
                View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        }
    }

    @Override public String getInitialRoute() { return "/"; }
    @Override public String getDartEntrypointFunctionName() { return "main"; }
}
