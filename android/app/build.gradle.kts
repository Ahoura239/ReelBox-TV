import com.android.build.api.artifact.ScopedArtifact
import com.android.build.api.variant.ScopedArtifacts
import java.io.InputStream
import java.util.jar.JarEntry
import java.util.jar.JarFile
import java.util.jar.JarOutputStream

import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter forwards --dart-define as comma-separated, individually base64-encoded entries.
// Select the TV overlay without introducing a flavor or changing Flutter's APK task names.
val reelboxTv = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .filter { it.isNotEmpty() }
    .map { Base64.getDecoder().decode(it).toString(Charsets.UTF_8) }
    .lastOrNull { it.startsWith("REELBOX_TV=") } == "REELBOX_TV=true"

android {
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
    implementation("androidx.core:core:1.16.0")
    implementation("androidx.media:media:1.6.0")
}

flutter {
    source = "../.."
}

// The pinned embedding ships an optional Play Store split loader. ReelBox has
// no deferred components. Drop just the unused loader before dexing, without
// shrinking or rewriting the rest of the Flutter embedding and its plugins.
abstract class RemovePlayStoreLoader : DefaultTask() {
    @get:Classpath abstract val inputJars: ListProperty<RegularFile>
    @get:Classpath abstract val inputDirectories: ListProperty<Directory>
    @get:OutputFile abstract val output: RegularFileProperty

    @TaskAction fun run() {
        val manager = "io/flutter/embedding/engine/deferredcomponents/PlayStoreDeferredComponentManager"
        val expected = setOf(
            "io/flutter/embedding/android/FlutterPlayStoreSplitApplication.class",
            "$manager.class", "${manager}\$1.class", "${manager}\$FeatureInstallStateUpdatedListener.class",
        )
        val removed = mutableSetOf<String>()
        val written = mutableSetOf<String>()
        val outputFile = output.get().asFile
        outputFile.parentFile.mkdirs()
        try {
            JarOutputStream(outputFile.outputStream().buffered()).use { jar ->
                fun copy(name: String, content: () -> InputStream) {
                    if (!name.endsWith(".class") || name == "module-info.class" || name.startsWith("META-INF/versions/")) return
                    if (name in expected) {
                        check(removed.add(name)) { "Duplicate Flutter split loader class: $name" }
                        return
                    }
                    check(written.add(name)) { "Duplicate Android runtime class: $name" }
                    jar.putNextEntry(JarEntry(name).apply { time = 0 })
                    content().use { it.copyTo(jar) }
                    jar.closeEntry()
                }
                inputJars.get().forEach { input ->
                    JarFile(input.asFile).use { source ->
                        source.entries().asSequence().filterNot { it.isDirectory }.sortedBy { it.name }.forEach { entry ->
                            copy(entry.name) { source.getInputStream(entry) }
                        }
                    }
                }
                inputDirectories.get().forEach { input ->
                    val root = input.asFile
                    root.walkTopDown().filter { it.isFile }.sortedBy { it.relativeTo(root).invariantSeparatorsPath }.forEach { file ->
                        copy(file.relativeTo(root).invariantSeparatorsPath) { file.inputStream() }
                    }
                }
            }
            check(removed == expected) { "Flutter split loader changed; missing ${expected - removed}" }
        } catch (failure: Throwable) {
            outputFile.delete()
            throw failure
        }
    }
}

androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
    val filter = tasks.register<RemovePlayStoreLoader>("removePlayStoreLoader")
    variant.artifacts.forScope(ScopedArtifacts.Scope.ALL).use(filter).toTransform(
        ScopedArtifact.CLASSES, RemovePlayStoreLoader::inputJars,
        RemovePlayStoreLoader::inputDirectories, RemovePlayStoreLoader::output,
    )
}
