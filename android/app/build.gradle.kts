import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Where the release key is, and its password. Not in the repository; see
// docs/RELEASING.md. Without it a release build gets this machine's debug key:
// fine for trying it out, but it can't update an app signed with another key.
val keyFile = rootProject.file("key.properties")
val releaseKey = Properties().apply { if (keyFile.exists()) keyFile.reader().use(::load) }

android {
    namespace = "com.georgeenglezos.rarm"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.georgeenglezos.rarm"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // raw_hash (FFI plugin) requires API 24; must be >= its minSdk or the
        // Android build fails with a manifest-merge minSdk conflict.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("password")
                keyAlias = "rarm"
                keyPassword = releaseKey.getProperty("password")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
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
    // FileProvider (androidx.core): hands a ROM file to an emulator app as a
    // content:// URI, the only form Android allows for cross-app file access.
    implementation("androidx.core:core-ktx:1.13.1")
}
