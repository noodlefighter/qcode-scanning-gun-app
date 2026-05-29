import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    rootProject.file("local.properties").inputStream().use { load(it) }
}

val flutterSdkPath = localProperties.getProperty("flutter.sdk")
require(!flutterSdkPath.isNullOrBlank()) { "flutter.sdk not set in local.properties" }

val flutterEngineReleaseDir = layout.buildDirectory.get().asFile.resolve("flutter-engine-release-jniLibs")

val prepareFlutterEngineReleaseJniLibs =
    tasks.register<Sync>("prepareFlutterEngineReleaseJniLibs") {
        val engineRoot = File(flutterSdkPath, "bin/cache/artifacts/engine")
        from(zipTree(File(engineRoot, "android-arm64-release/flutter.jar"))) {
            include("lib/arm64-v8a/libflutter.so")
            eachFile {
                path = path.removePrefix("lib/")
            }
            includeEmptyDirs = false
        }
        from(zipTree(File(engineRoot, "android-arm-release/flutter.jar"))) {
            include("lib/armeabi-v7a/libflutter.so")
            eachFile {
                path = path.removePrefix("lib/")
            }
            includeEmptyDirs = false
        }
        from(zipTree(File(engineRoot, "android-x64-release/flutter.jar"))) {
            include("lib/x86_64/libflutter.so")
            eachFile {
                path = path.removePrefix("lib/")
            }
            includeEmptyDirs = false
        }
        into(flutterEngineReleaseDir)
    }

android {
    namespace = "com.example.qcode_scanning_gun_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.qcode_scanning_gun_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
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

dependencies {
    implementation("androidx.lifecycle:lifecycle-runtime:2.8.7")
    implementation("com.getkeepsafe.relinker:relinker:1.4.5")
}

android.sourceSets.getByName("release").jniLibs.srcDir(flutterEngineReleaseDir)

tasks.matching { it.name == "mergeReleaseJniLibFolders" }.configureEach {
    dependsOn(prepareFlutterEngineReleaseJniLibs)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
