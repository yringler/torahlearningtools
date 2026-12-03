plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Upload-key signing, from environment variables so no secret is ever in the repo (the same variables as
// apps/android/app/build.gradle.kts). Without ANDROID_KEYSTORE_PATH the release build is unsigned
// (fine locally, rejected by Play).
val keystorePath: String? = System.getenv("ANDROID_KEYSTORE_PATH")

android {
    // NEVER change the applicationId after the app is on Play: a new id is a brand-new app with no installs.
    namespace = "com.torahlearningtools.family"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.torahlearningtools.family"
        minSdk = 24
        targetSdk = 36
        // From pubspec.yaml, or --build-number / --build-name (CI uses the workflow run number).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystorePath != null) {
            create("upload") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: "upload"
                // PKCS12 keystores (keytool's default) use one password for the store and the key.
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD") ?: System.getenv("ANDROID_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            // Lets a debug build sit next to the Play build on the same phone.
            applicationIdSuffix = ".debug"
        }
        release {
            if (keystorePath != null) signingConfig = signingConfigs.getByName("upload")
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
