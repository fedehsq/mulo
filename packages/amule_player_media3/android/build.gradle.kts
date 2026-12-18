// The Media3 player's Android module. No buildscript: it is always built by the host app's
// Gradle project, which brings the AGP and Kotlin versions, as for the other plugins.
plugins {
    id("com.android.library")
}

group = "amule.player.media3"
version = "1.0"

// `configure<LibraryExtension>` and not `android { }`, as in the other plugins: the new DSL's
// type works whether or not the host app keeps `android.newDsl=false`.
configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "amule.player.media3"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.directories.add("src/main/kotlin")
        }
        getByName("test") {
            java.directories.add("src/test/kotlin")
        }
    }

    defaultConfig {
        // Flutter's own minimum; Media3 asks for 23.
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // ExoPlayer alone: it brings -common, -container, -datasource, -decoder, -extractor and
    // Guava. Never -ui, -session, the HLS, DASH, SmoothStreaming or RTSP modules, a
    // -datasource-* or -decoder-ffmpeg: the player opens one progressive file over HTTP and
    // nothing else (guarded). A plain version, as a published plugin's must be: the app that
    // ships it pins the exact one with `strictly` (apps/tv/android/app/build.gradle.kts).
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    testImplementation("junit:junit:4.13.2")
}
