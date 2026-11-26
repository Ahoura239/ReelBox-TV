import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = file(System.getenv("REELBOX_SIGNING_PROPERTIES")
    ?: "${System.getProperty("user.home")}/.config/reelbox-signing/keystore.properties")
val signingProperties = Properties().apply {
    if (signingFile.isFile) signingFile.inputStream().use { load(it) }
}

// Flutter forwards --dart-define as comma-separated, individually base64-encoded entries.
// Select the TV overlay without introducing a flavor or changing Flutter's APK task names.
val reelboxTv = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .filter { it.isNotEmpty() }
    .map { Base64.getDecoder().decode(it).toString(Charsets.UTF_8) }
    .lastOrNull { it.startsWith("REELBOX_TV=") } == "REELBOX_TV=true"

android {
    signingConfigs {
        create("release") {
            if (signingFile.isFile) {
                storeFile = file(signingProperties.getProperty("storeFile"))
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }
    namespace = "org.reelbox.reelbox"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // Dependency release-lint analysis exceeded this host's memory/time budget.
    // Run Android lint separately on a larger machine before store distribution.
    lint {
        checkReleaseBuilds = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (reelboxTv) "org.reelbox.tv" else "org.reelbox.app"
        // This delivery targets ARM64. Exclude dependency-only ABIs that lack
        // Flutter's libapp/libflutter and would falsely advertise support.
        ndk {
            abiFilters.clear()
            abiFilters.add(if (reelboxTv && providers.gradleProperty("target-platform").orNull == "android-arm") "armeabi-v7a" else "arm64-v8a")
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24) // Native default-network callback / scoped media lifecycle.
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (reelboxTv) {
        sourceSets.named("main") {
            res.srcDir("src/tv/res")
        }
    }

    buildTypes {
        release {
            // Missing release keys fail closed; never use Android's debug signer.
            signingConfig = signingConfigs.getByName("release")
            // Keep Dart AOT release mode; avoid the Java R8/resource shrinker
            // on the constrained build host. This increases APK size.
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

androidComponents {
    if (reelboxTv) {
        onVariants { variant ->
            variant.sources.manifests.addStaticManifestFile("src/tv/AndroidManifest.xml")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Maven Central metadata verified 2026-11-04: latest stable 3.7.7;
    // 4.0.0-eap29 is a prerelease. API checked against published sources/classes.jar.
    implementation("org.videolan.android:libvlc-all:3.7.7")
    // Google currently documents 23.0.0, but its MediaRouter 1.9 beta requires
    // compileSdk 37. Use verified 22.3.1 on this repository's installed SDK 35.
    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")
    implementation("androidx.appcompat:appcompat:1.7.1")
    implementation("androidx.core:core:1.16.0")
    implementation("androidx.mediarouter:mediarouter:1.8.1")
}

flutter {
    source = "../.."
}
