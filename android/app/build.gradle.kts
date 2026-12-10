import java.io.FileInputStream
import java.util.Properties

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "co.fwglobal.fluenta"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "co.fwglobal.fluenta"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { rootProject.file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // Without key.properties (it is not in git) a release build is signed
            // with the debug key: fine for testing, but Play rejects it.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("android/key.properties not found: release build uses the debug key and can't be uploaded to Play.")
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // AdMost mediation (AMR) + networks: AdMob/AdX, InMobi, Liftoff, Pangle,
    // Unity Ads. The `.a49` adapters require core SDK 3.3.0.
    implementation("com.admost.sdk:amr:3.3.0")
    implementation("com.google.android.gms:play-services-ads:24.2.0")
    implementation("com.admost.sdk:admob-adapter:24.0.0.1.a49")
    implementation("com.admost.sdk:inmobi-unified-adapter:11.3.0.a49")
    implementation("com.admost.sdk:vungle-adapter:7.7.4.a49")
    implementation("com.admost.sdk:tiktok-adapter:8.1.0.4.a49")
    implementation("com.admost.sdk:unity-adapter:4.19.0.a49")

    // Required by the AdMost adapters.
    implementation("com.google.android.gms:play-services-base:18.6.0")
    implementation("com.google.android.gms:play-services-ads-identifier:18.0.1")
    implementation("com.android.installreferrer:installreferrer:2.2")

    // Google UMP consent form (MainActivity).
    implementation("com.google.android.ump:user-messaging-platform:3.2.0")
}
