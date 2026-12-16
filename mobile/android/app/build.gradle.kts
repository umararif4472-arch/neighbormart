import java.io.FileInputStream
import java.util.Properties

// Release (upload) signing credentials live OUTSIDE the repo in
// mobile/android/key.properties (git-ignored), pointing at the upload
// keystore. When the file is absent — local dev, private test builds —
// release builds fall back to the fixed debug keystore below, exactly
// as before. CI writes key.properties from GitHub secrets for the
// Play Store AAB build (.github/workflows/build-aab.yml).
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
    // Must come after google-services (per Firebase Crashlytics docs).
    id("com.google.firebase.crashlytics")
}

android {
    namespace = "com.neighbormart.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Application ID for NeighborMart (renamed from Borrow Don't Buy on 2026-11-08).
        applicationId = "com.neighbormart.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Version comes from pubspec.yaml.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        getByName("debug") {
            // The project's FIXED debug keystore, committed at
            // mobile/android/debug.keystore on purpose (standard debug
            // credentials). Its SHA-1 (01:77:91:51...C0:D4) is the one
            // registered in Firebase, so Google Sign-In works in these
            // builds. Pinned explicitly: relying on the default
            // ~/.android/debug.keystore location proved unreliable in
            // CI (each runner signed with a freshly generated key).
            storeFile = file("../debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        create("release") {
            // Play Store upload key, from key.properties (see top of
            // file). Only populated when that file exists; the release
            // buildType below only selects this config in that case.
            if (keystorePropertiesFile.exists()) {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // With key.properties present (CI AAB build): signed with
            // the Play Store upload key. Without it (local/private
            // test builds): signed with the fixed debug key above so
            // the APK installs directly and keeps the registered
            // SHA-1, exactly as before.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // Crashlytics (Wave 2, F): these builds are not obfuscated
            // and CI has no reason to upload mapping/native symbols —
            // the upload tasks require a network round-trip to
            // Firebase and would fail (or stall) the build when they
            // cannot complete. Crash REPORTING is unaffected: reports
            // still upload from the device at runtime. Re-enable for a
            // real store release built with --obfuscate.
            extensions.configure<com.google.firebase.crashlytics.buildtools.gradle.CrashlyticsExtension> {
                mappingFileUploadEnabled = false
                nativeSymbolUploadEnabled = false
            }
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
