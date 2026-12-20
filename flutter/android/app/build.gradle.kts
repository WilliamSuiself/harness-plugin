plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.memorypets.memorypets"
    // flutter_tts (companion 语音 spike 依赖) 要求编译期 SDK >= 36。
    compileSdk = 36
    // Bumped to match what every plugin in this project (flutter_local_notifications,
    // flutter_secure_storage, flutter_tts, sherpa_onnx_*, sqlcipher_flutter_libs,
    // tflite_flutter, ...) actually requests — NDKs are backward compatible, so using
    // the highest requested version avoids Gradle installing/juggling two NDK side by side.
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        // flutter_local_notifications 的 zonedSchedule 用到了 java.time
        // API，在低于 Android 8 (API 26) 的设备上需要靠 core library
        // desugaring 补齐，因此即使我们 minSdk=24 也要开这个。
        isCoreLibraryDesugaringEnabled = true
    }


    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.memorypets.memorypets"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // flutter_tts (companion 语音 spike 依赖) requires minSdk >= 24.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// Replaces the deprecated `android { kotlinOptions { jvmTarget = ... } }` DSL,
// which AGP 9 / Kotlin 2.5 now raise as a hard compile error (not just a warning).
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
