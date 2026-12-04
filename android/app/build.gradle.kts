plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.chaquo.python")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "opensource.jmtt2mic"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "opensource.jmtt2mic"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64") }
        minSdk = flutter.minSdkVersion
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

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

chaquopy {
    defaultConfig {
        version = "3.11"
        pip {
            // jmcomic's requests backend uses these packages without curl-cffi.
            options("--no-deps")
            // 2.7.x eagerly imports its curl-cffi-only async client on Android.
            // The offline queue uses only this version's synchronous requests API.
            install("jmcomic==2.6.12")
            install("commonx==0.6.38")
            install("requests==2.32.5")
            install("PySocks==1.7.1")
            install("certifi==2025.11.12")
            install("charset-normalizer==3.4.4")
            install("idna==3.11")
            install("urllib3==2.6.3")
            install("pillow==11.0.0")
            // --no-deps also disables the Android wheels' native dependencies.
            install("chaquopy-freetype==2.9.1")
            install("chaquopy-libjpeg==1.5.3")
            install("pycryptodome==3.21.0")
            install("pyyaml==6.0.3")
            install("chaquopy-libyaml==0.2.5")
        }
    }
}
