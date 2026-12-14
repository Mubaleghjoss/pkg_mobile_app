package id.pkgenerus.pkgenerus_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var pending: MethodChannel.Result? = null
    private val permission = Manifest.permission.POST_NOTIFICATIONS
    private val requestPush = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        val result = pending
        pending = null
        try {
            result?.success(if (granted) pushStatus() else if (shouldShowRequestPermissionRationale(permission)) "denied" else "settings")
        } catch (_: SecurityException) {
            result?.success("settings")
        }
    }

    private fun pushStatus(): String = when {
        Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(this, permission) != PackageManager.PERMISSION_GRANTED ->
            if (shouldShowRequestPermissionRationale(permission)) "rationale" else "request"
        NotificationManagerCompat.from(this).areNotificationsEnabled() -> "granted"
        else -> "settings"
    }
    private val channelName = "pkgenerus/update"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pkgenerus/push")
            .setMethodCallHandler { call, result ->
                try {
                    val status = pushStatus()
                    when (call.method) {
                        "status" -> result.success(status)
                        "channelSettings" -> {
                            val id = call.arguments as? String
                            val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null))
                            val target = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                id != null && NotificationManagerCompat.from(this).getNotificationChannel(id) != null
                            ) {
                                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                    putExtra(Settings.EXTRA_CHANNEL_ID, id)
                                }
                            } else details
                            try {
                                startActivity(target)
                            } catch (_: android.content.ActivityNotFoundException) {
                                startActivity(details)
                            }
                            result.success(null)
                        }
                        "settings" -> {
                            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                            result.success(null)
                        }
                        "request" -> when {
                            pending != null -> result.success("denied")
                            status == "request" || (status == "rationale" && call.arguments == true) -> {
                                pending = result
                                requestPush.launch(permission)
                            }
                            else -> result.success(status)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if (pending === result) pending = null
                    result.error("PERMISSION", "Tidak dapat mengubah izin.", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pkgenerus/announcements")
            .setMethodCallHandler { call, result ->
                if (call.method != "openLink") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uri = Uri.parse(call.arguments as? String ?: "")
                if (uri.scheme != "https" || uri.host.isNullOrBlank() || uri.userInfo != null ||
                    uri.port != -1 || uri.encodedAuthority != uri.host || '\\' in uri.toString()) {
                    result.error("INVALID_URL", "Gunakan HTTPS tanpa port atau kredensial.", null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success(null)
                } catch (_: Exception) {
                    result.error("NO_BROWSER", "Browser tidak tersedia.", null)
                }
            }
        // Browser owns its own web login and can print QR sheets. Never pass app credentials.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pkgenerus/admin-browser")
            .setMethodCallHandler { call, result ->
                if (call.method != "openOperation") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uri = Uri.parse(call.argument<String>("url").orEmpty())
                val local = uri.host in setOf("127.0.0.1", "localhost", "10.0.2.2")
                val safeScheme = uri.scheme == "https" || (local && uri.scheme == "http")
                val allowed = Regex("/mobile/admin/operations/(attendance|agenda|student-qr|rpp|quran)")
                if (!safeScheme || uri.host.isNullOrBlank() || uri.userInfo != null ||
                    uri.query != null || uri.fragment != null || !allowed.matches(uri.encodedPath.orEmpty())) {
                    result.error("INVALID_URL", "Gunakan HTTPS atau server lokal.", null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success(null)
                } catch (_: android.content.ActivityNotFoundException) {
                    result.error("NO_BROWSER", "Browser tidak ditemukan.", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "preferredAbi") {
                    result.success(if (Build.VERSION.SDK_INT >= 21) Build.SUPPORTED_ABIS.firstOrNull() else null)
                    return@setMethodCallHandler
                }
                if (call.method != "openApkFile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val rawPath = call.argument<String>("path")
                val file: File? = rawPath?.let { File(it) }
                if (file == null || !file.isFile || file.extension != "apk" ||
                    file.canonicalFile.parentFile != File(cacheDir.canonicalFile, "updates")
                ) {
                    result.error("INVALID_FILE", "File update tidak valid.", null)
                    return@setMethodCallHandler
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                            data = Uri.parse("package:$packageName")
                        })
                        result.success("settings")
                        return@setMethodCallHandler
                    }
                    val contentUri = FileProvider.getUriForFile(
                        this,
                        "${applicationContext.packageName}.fileprovider",
                        file,
                    )
                    startActivity(Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(contentUri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                    result.success("installer")
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message, null)
                }
            }
    }
}
