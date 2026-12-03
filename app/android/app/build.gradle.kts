import java.io.File

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.sparkdrop.sparkdrop"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "app.sparkdrop.sparkdrop"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            // Flutter ships engine artifacts for these three ABIs. 32-bit x86 is
            // not supported by the Flutter engine; x86_64 covers emulators.
            abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64")
        }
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

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}

// Build the Rust bridge for the ABIs the app ships. `cargo ndk` is used so the
// same crates compile for Android and desktop; the output is a build artifact
// and is not committed.
val repoRoot = rootProject.projectDir.resolve("../..").canonicalFile
val coreDir = File(repoRoot, "core")
val jniLibsDir = File(projectDir, "src/main/jniLibs")

val cargoNdk by tasks.registering(Exec::class) {
    group = "rust"
    description = "Build sparkdrop-bridge for Android with cargo ndk"
    workingDir = coreDir
    val ndk = runCatching { android.ndkDirectory.absolutePath }.getOrNull()
    if (ndk != null) {
        environment("ANDROID_NDK_HOME", ndk)
        environment("ANDROID_NDK_ROOT", ndk)
    }
    inputs.dir(File(coreDir, "crates"))
    inputs.file(File(coreDir, "Cargo.toml"))
    outputs.dir(jniLibsDir)
    commandLine(
        "cargo",
        "ndk",
        "-t",
        "armeabi-v7a",
        "-t",
        "arm64-v8a",
        "-t",
        "x86_64",
        "-o",
        jniLibsDir.absolutePath,
        "build",
        "-p",
        "sparkdrop-bridge",
        "--release",
    )
}

tasks.matching { it.name.matches(Regex("merge.*JniLibFolders")) }.configureEach {
    dependsOn(cargoNdk)
}
