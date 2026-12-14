import com.flutter.gradle.tasks.BaseFlutterTask
import groovy.json.JsonSlurper
import java.util.Base64
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Kredensial signing rilis dibaca dari android/key.properties (di luar git).
// Catatan: di Kotlin DSL, `java` di scope Project menunjuk ke JavaPluginExtension,
// sehingga `java.util.Properties()` gagal ("Unresolved reference 'util'").
// Karena itu Properties/FileInputStream diimpor eksplisit di atas.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val usbQa = providers.environmentVariable("PKG_USB_QA").orNull == "1"
val appId = "id.pkgenerus.pkgenerus_app"
val qaSuffix = ".notifqa"

// Fail closed for release, without blocking debug QA during configuration.
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    val signingConfigured = keystoreProperties.isNotEmpty()
    doFirst {
        if (!signingConfigured) throw GradleException("Release requires android/key.properties; see docs/mobile-release.md")
    }
}

if (!usbQa && !file("src/debug/google-services.json").isFile && !file("google-services.json").isFile) {
    // Offline QA only. Run flutter clean before switching Firebase environments.
    tasks.matching { it.name == "processDebugGoogleServices" }.configureEach { enabled = false }
}

if (usbQa) {
    // Never reuse normal debug Firebase resources, even on incremental builds.
    val config = file("src/usbQa/google-services.json").takeIf { it.isFile }
        ?: file("google-services.json")
    val clients = if (config.isFile) (JsonSlurper().parse(config) as Map<*, *>)["client"] as? List<*> else null
    val registered = clients.orEmpty().any { client ->
        val info = (client as? Map<*, *>)?.get("client_info") as? Map<*, *>
        val androidInfo = info?.get("android_client_info") as? Map<*, *>
        androidInfo?.get("package_name") == appId + qaSuffix
    }
    layout.buildDirectory.set(rootProject.layout.buildDirectory.dir(if (registered) "usbQa" else "usbQaNoFirebase"))
    afterEvaluate {
        tasks.named<com.google.gms.googleservices.GoogleServicesTask>("processDebugGoogleServices") {
            if (registered) googleServicesJsonFiles.set(listOf(config)) else enabled = false
        }
        tasks.named<BaseFlutterTask>("compileFlutterBuildDebug") {
            val flag = Base64.getEncoder().encodeToString("PKG_USB_QA=true".toByteArray())
            dartDefines = listOfNotNull(dartDefines?.takeIf { it.isNotBlank() }, flag).joinToString(",")
        }
    }
}

android {
    namespace = "id.pkgenerus.pkgenerus_app"
    // compileSdk 37 diperlukan oleh flutter_secure_storage 11.x (AAR metadata
    // menolak compile di bawah 37).
    //
    // Catatan lingkungan: SDK manager pada toolchain portabel memasang platform
    // ini sebagai direktori `platforms/android-37.0` dengan
    // `AndroidVersion.ApiLevel=37.0`, sementara Gradle mencari `android-37`.
    // Direktori `platforms/android-37` (ApiLevel=37) sudah disiapkan di
    // E:\hermes\tools\android-sdk; lihat docs/RANCANGAN-FLUTTER.md.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 19.x memakai API java.time lewat
        // desugaring; tanpa flag ini build release gagal pada minSdk < 26.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = appId
        manifestPlaceholders["appLabel"] = "PKG Panunggangan"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Direct APK downloads: compress native libraries; Android extracts them at install time.
    packaging {
        jniLibs.useLegacyPackaging = true
    }

    signingConfigs {
        create("release") {
            // Diisi hanya bila android/key.properties tersedia; kalau tidak,
            // biarkan kosong agar `flutter build apk --debug` tetap bisa jalan.
            if (keystoreProperties.isNotEmpty()) {
                // Resolve relative paths from android/, where key.properties lives;
                // rootProject.file also preserves absolute storeFile paths.
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            if (usbQa) {
                applicationIdSuffix = qaSuffix
                ndk.abiFilters.add("arm64-v8a")
                manifestPlaceholders["appLabel"] = "PKGenerus Uji"
            }
        }
        release {
            // APK rilis WAJIB ditandatangani keystore sendiri. Tanpa
            // key.properties build release gagal cepat, bukan diam-diam
            // memakai kunci debug (APK debug tidak boleh dibagikan ke publik).
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

if (usbQa) {
    androidComponents.onVariants(androidComponents.selector().withBuildType("debug")) { variant ->
        variant.packaging.jniLibs.excludes.addAll("**/armeabi-v7a/**", "**/x86_64/**", "**/x86/**")
    }
}

// Deterministic original chimes, rendered only into the variant's generated res.
@CacheableTask
abstract class GenerateNotificationSounds : DefaultTask() {
    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun generate() {
        val raw = outputDir.dir("raw").get().asFile.apply { mkdirs() }
        val rate = 24000
        fun chime(name: String, intervalMs: Int, tailMs: Int, vararg notes: Double) {
            val step = intervalMs * rate / 1000
            val tail = tailMs * rate / 1000
            val samples = step * notes.lastIndex + tail
            val dataSize = samples * 2
            val wav = ByteBuffer.allocate(44 + dataSize).order(ByteOrder.LITTLE_ENDIAN)
            wav.put("RIFF".toByteArray()).putInt(36 + dataSize).put("WAVEfmt ".toByteArray())
            wav.putInt(16).putShort(1).putShort(1).putInt(rate).putInt(rate * 2)
            wav.putShort(2).putShort(16).put("data".toByteArray()).putInt(dataSize)
            repeat(samples) { frame ->
                var mix = 0.0
                notes.forEachIndexed { i, hz ->
                    val n = frame - i * step
                    if (n in 0 until tail) {
                        val phase = 2.0 * Math.PI * hz * n / rate
                        val remaining = 1.0 - n.toDouble() / (tail - 1)
                        val envelope = minOf(1.0, n / (rate * 0.012)) * remaining * remaining
                        mix += envelope * (Math.sin(phase) + 0.12 * remaining * Math.sin(2.01 * phase))
                    }
                }
                wav.putShort((mix * 8500).toInt().toShort())
            }
            raw.resolve("pkg_$name.wav").writeBytes(wav.array())
        }
        chime("chat", 84, 235, 740.0, 988.0)
        chime("task", 134, 310, 880.0, 659.0)
        chime("success", 116, 390, 523.25, 659.25, 987.77)
        chime("reminder", 212, 325, 698.46, 698.46)
        chime("info", 0, 480, 587.33)
    }
}

androidComponents.onVariants { variant ->
    val suffix = variant.name.replaceFirstChar { it.uppercaseChar() }
    val sounds = tasks.register<GenerateNotificationSounds>("generate${suffix}NotificationSounds")
    variant.sources.res?.addGeneratedSourceDirectory(sounds, GenerateNotificationSounds::outputDir)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-ktx:1.10.1")
    // Dibutuhkan oleh isCoreLibraryDesugaringEnabled di atas.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
