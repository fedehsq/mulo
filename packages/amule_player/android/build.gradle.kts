// The player's Android module: the surface output (a SurfaceView mpv draws on). No
// buildscript: it is always built by the host app's Gradle project, which brings the AGP
// and Kotlin versions, as for the engine plugin.
plugins {
    id("com.android.library")
}

group = "amule.player"
version = "1.0"

// `configure<LibraryExtension>` and not `android { }`, as in the engine plugin: the new
// DSL's type works whether or not the host app keeps `android.newDsl=false`.
configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "amule.player"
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
        // Flutter's own minimum: nothing here needs more. `Surface.setFrameRate` (API 30)
        // is chosen by the API level at run time (`frameRateCallFor`).
        minSdk = 24
    }
}

// No `kotlin-android` plugin, as in the engine plugin: AGP 9 builds Kotlin, or Flutter
// applies KGP to the plugins.
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}
