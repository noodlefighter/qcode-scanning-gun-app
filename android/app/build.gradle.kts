import java.io.File
import java.util.Properties
import com.android.build.gradle.LibraryExtension
import org.gradle.api.tasks.compile.JavaCompile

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

val engineRoot = File(flutterSdkPath, "bin/cache/artifacts/engine")

fun registerPrepareFlutterEngineJniLibs(
    taskName: String,
    outputDirName: String,
    engineArtifacts: List<Pair<String, String>>,
) = tasks.register<Sync>(taskName) {
    val outputDir = layout.buildDirectory.get().asFile.resolve(outputDirName)
    for ((engineVariantDir, abiDir) in engineArtifacts) {
        from(zipTree(File(engineRoot, "$engineVariantDir/flutter.jar"))) {
            include("lib/$abiDir/libflutter.so")
            eachFile {
                path = path.removePrefix("lib/")
            }
            includeEmptyDirs = false
        }
    }
    into(outputDir)
}

val flutterEngineDebugDir = layout.buildDirectory.get().asFile.resolve("flutter-engine-debug-jniLibs")
val flutterEngineProfileDir = layout.buildDirectory.get().asFile.resolve("flutter-engine-profile-jniLibs")
val flutterEngineReleaseDir = layout.buildDirectory.get().asFile.resolve("flutter-engine-release-jniLibs")

val prepareFlutterEngineDebugJniLibs =
    registerPrepareFlutterEngineJniLibs(
        taskName = "prepareFlutterEngineDebugJniLibs",
        outputDirName = "flutter-engine-debug-jniLibs",
        engineArtifacts = listOf(
            "android-arm64" to "arm64-v8a",
            "android-arm" to "armeabi-v7a",
            "android-x64" to "x86_64",
        ),
    )

val prepareFlutterEngineProfileJniLibs =
    registerPrepareFlutterEngineJniLibs(
        taskName = "prepareFlutterEngineProfileJniLibs",
        outputDirName = "flutter-engine-profile-jniLibs",
        engineArtifacts = listOf(
            "android-arm64-profile" to "arm64-v8a",
            "android-arm-profile" to "armeabi-v7a",
            "android-x64-profile" to "x86_64",
        ),
    )

val prepareFlutterEngineReleaseJniLibs =
    registerPrepareFlutterEngineJniLibs(
        taskName = "prepareFlutterEngineReleaseJniLibs",
        outputDirName = "flutter-engine-release-jniLibs",
        engineArtifacts = listOf(
            "android-arm64-release" to "arm64-v8a",
            "android-arm-release" to "armeabi-v7a",
            "android-x64-release" to "x86_64",
        ),
    )

android {
    namespace = "com.example.qcode_scanning_gun_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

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
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-runtime:2.8.7")
    implementation("androidx.window:window-java:1.0.0")
    implementation("com.getkeepsafe.relinker:relinker:1.4.5")
    implementation(project(":mobile_scanner"))
}

project(":mobile_scanner").afterEvaluate {
    extensions.findByType(LibraryExtension::class.java)
        ?.buildTypes
        ?.getByName("release")
        ?.isMinifyEnabled = false
}

val generatedPluginRegistrant =
    layout.projectDirectory.file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java").asFile

android.sourceSets.getByName("debug").jniLibs.srcDir(flutterEngineDebugDir)
android.sourceSets.getByName("profile").jniLibs.srcDir(flutterEngineProfileDir)
android.sourceSets.getByName("release").jniLibs.srcDir(flutterEngineReleaseDir)

tasks.withType<JavaCompile>().configureEach {
    doFirst {
        if (!generatedPluginRegistrant.exists()) return@doFirst

        val original = generatedPluginRegistrant.readText()
        if (!original.contains("dev.steenbakker.mobile_scanner.MobileScannerPlugin")) return@doFirst

        val patched =
            original
                .replace(
                    "import io.flutter.embedding.engine.FlutterEngine;\n",
                    "import io.flutter.embedding.engine.FlutterEngine;\nimport io.flutter.embedding.engine.plugins.FlutterPlugin;\n",
                )
                .replace(
                    "      flutterEngine.getPlugins().add(new dev.steenbakker.mobile_scanner.MobileScannerPlugin());",
                    """
      FlutterPlugin plugin =
          (FlutterPlugin)
              Class.forName("dev.steenbakker.mobile_scanner.MobileScannerPlugin")
                  .getDeclaredConstructor()
                  .newInstance();
      flutterEngine.getPlugins().add(plugin);
                    """.trimIndent(),
                )
                .replace(
                    "Log.e(TAG, \"Error registering plugin mobile_scanner, dev.steenbakker.mobile_scanner.MobileScannerPlugin\", e);",
                    """
      Log.e(
          TAG,
          "Error registering plugin mobile_scanner via reflection, dev.steenbakker.mobile_scanner.MobileScannerPlugin",
          e);
                    """.trimIndent(),
                )

        if (patched != original) {
            generatedPluginRegistrant.writeText(patched)
        }
    }
}

tasks.matching { it.name == "mergeDebugJniLibFolders" }.configureEach {
    dependsOn(prepareFlutterEngineDebugJniLibs)
}

tasks.matching { it.name == "mergeProfileJniLibFolders" }.configureEach {
    dependsOn(prepareFlutterEngineProfileJniLibs)
}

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
