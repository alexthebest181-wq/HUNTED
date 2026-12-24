plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.huntedgame.hunted"
    compileSdk = maxOf(flutter.compileSdkVersion, 37) // the Bluetooth and permission plugins need 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true // needed by flutter_local_notifications
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.huntedgame.hunted"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The same key must sign every update, or phones refuse to install it over the old version.
    val storePath = System.getenv("HUNTED_KEYSTORE")
    signingConfigs {
        if (storePath != null) create("release") {
            storeFile = file(storePath)
            storePassword = System.getenv("HUNTED_KEYSTORE_PASSWORD")
            keyAlias = "hunted"
            keyPassword = System.getenv("HUNTED_KEYSTORE_PASSWORD")
        }
    }

    // Phones use ARM. Some libraries also bring 21 MB of PC emulator files, which the app cannot run on anyway.
    packaging { jniLibs { excludes += listOf("lib/x86/**", "lib/x86_64/**") } }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (storePath != null) "release" else "debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
