import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signature comes from android/key.properties, out of git like the
// keystore it points to (android/.gitignore): the TV's file and key, not the
// phone app's (`apps/mulo/android/key.properties`). The file is read only if
// it exists: debug and `flutter test` do not need it.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) keystorePropertiesFile.inputStream().use(::load)
}

// An incomplete key.properties must not break the configuration: `file(null)` on
// a missing storeFile made debug and JUnit fail too. Here we only note what is
// missing; checkReleaseSigning is what stops, and only for the release.
val missingSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .filter { keystoreProperties.getProperty(it).isNullOrBlank() }

android {
    namespace = "com.fedeveloper.mulo.tv"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Never changed after the first install: a new id is another app, with an
        // empty keychain and every phone to pair again.
        applicationId = "com.fedeveloper.mulo.tv"
        // 25 is Fire OS 6, chosen so as not to exclude the oldest Fire TVs; tried
        // only on API 30 (Fire OS 8, docs/vendor/fire_tv.md, 2026-11-17).
        // `flutter_secure_storage` 11 wants at least 24. The phone app's 29 is a
        // reason of the engine's, which is not here.
        minSdk = 25
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            // Old Fire TVs have a 32-bit userspace, new ones a 64-bit one: a single
            // APK, with both ABIs (media_kit brings libmpv for both). No x86: no TV
            // uses it. See disable-abi-filtering in gradle.properties, without
            // which the Flutter plugin clears this list.
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists() && missingSigningKeys.isEmpty()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                // Relative to android/app, as in Flutter's template.
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // No fallback to the debug key: see checkReleaseSigning.
            signingConfig = signingConfigs.findByName("release")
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

// Media3's exact version, as the app pins media_kit's in its pubspec: a file from strangers is
// parsed by Media3's extractors in our process, and an upgrade is a decision, read with its
// release notes. The player package declares a plain version, as a published plugin must; a
// Gradle dependency resolves to the highest version anything asks for, so `strictly` here,
// on every androidx.media3 module of the release runtime classpath (read from `./gradlew
// :app:dependencies --configuration releaseRuntimeClasspath`), equal to the package's
// (guarded).
dependencies {
    constraints {
        implementation("androidx.media3:media3-common") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-container") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-database") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-datasource") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-decoder") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-exoplayer") { version { strictly("1.11.1") } }
        implementation("androidx.media3:media3-extractor") { version { strictly("1.11.1") } }
    }
}

// A release signed with the debug key installs and runs, but Amazon's Appstore
// and Play reject it, and no properly signed update will ever replace it:
// better to stop here with a message than to find out later. Hooked to
// preReleaseBuild, which exists only for release builds: debug ones never see it.
val checkReleaseSigning = tasks.register("checkReleaseSigning") {
    val propertiesFile = keystorePropertiesFile
    val missingKeys = missingSigningKeys
    // Resolved as in the signingConfig, relative to android/app: a wrong path is
    // reported here, naming key.properties.
    val storeFile = keystoreProperties.getProperty("storeFile")
        ?.takeIf { it.isNotBlank() }
        ?.let { file(it) }
    doLast {
        if (!propertiesFile.exists()) {
            throw GradleException(
                "Release signing missing: $propertiesFile does not exist. " +
                    "See docs/development.md, «Build and run» › «TV».",
            )
        }
        if (missingKeys.isNotEmpty()) {
            throw GradleException(
                "Release signing incomplete: $propertiesFile lacks $missingKeys. " +
                    "See docs/development.md, «Build and run» › «TV».",
            )
        }
        if (storeFile != null && !storeFile.isFile) {
            throw GradleException(
                "Release signing: the keystore $storeFile (storeFile in $propertiesFile, " +
                    "relative to android/app) does not exist. " +
                    "See docs/development.md, «Build and run» › «TV».",
            )
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }
    .configureEach { dependsOn(checkReleaseSigning) }
