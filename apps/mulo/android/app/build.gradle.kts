import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signature comes from android/key.properties, outside git like the
// keystore it points to (android/.gitignore). The file is read only if present:
// debug, `flutter test` and the JUnit tests do not need it.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) keystorePropertiesFile.inputStream().use(::load)
}

// An incomplete key.properties must not break the configuration: `file(null)` on a
// missing storeFile made debug and JUnit fail too. Here we only note what is
// missing; checkReleaseSigning is what stops, and only for the release.
val missingSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
    .filter { keystoreProperties.getProperty(it).isNullOrBlank() }

android {
    namespace = "com.fedeveloper.mule4dummies"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.fedeveloper.mule4dummies"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 10: below it, Process.isAlive/waitFor(timeout) crash the runner
        // on API 24-25 and the export through MediaStore.Downloads does not exist.
        minSdk = 29
        // Flutter's (36 today). From 37 Android enforces its local-network protection:
        // the phone's home sharing will need ACCESS_LOCAL_NETWORK (at runtime,
        // NEARBY_DEVICES group) for the listener, the NSD registration and the
        // pairing announce. Below 37 INTERNET is enough, and it must not be declared.
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            // The engine exists only as a static arm64 binary: an APK for other ABIs
            // would install and then have nothing to start. Not compatible with
            // `flutter build apk --split-per-abi`: AGP refuses splits and abiFilters
            // together (see disable-abi-filtering in gradle.properties).
            abiFilters += "arm64-v8a"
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

    packaging {
        jniLibs {
            // Needed on Android 10+ to extract libamuled.so and libamuleapi.so into
            // nativeLibraryDir with execute permission, without altering the static
            // musl binaries while stripping symbols. The binaries come from the
            // `amule_engine` plugin, but packaging is the app's call: here.
            useLegacyPackaging = true
            keepDebugSymbols += setOf("**/libamuled.so", "**/libamuleapi.so")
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

// The engine binaries are downloaded, verified and patched by the `amule_engine`
// plugin (fetchAmuleBinaries<Variant>, in its build.gradle.kts), as generated jniLibs.

// A release signed with the debug key installs and runs, but Play rejects it and
// no properly signed update will ever replace it: better to stop here with a
// message than to find out later. Hooked to preReleaseBuild, which exists only
// for release builds: debug and testDebugUnitTest do not see it
// (testReleaseUnitTest, and so `./gradlew test`, do).
val checkReleaseSigning = tasks.register("checkReleaseSigning") {
    val propertiesFile = keystorePropertiesFile
    val missingKeys = missingSigningKeys
    // Resolved as in the signingConfig, relative to android/app: a wrong path
    // is reported here, naming key.properties.
    val storeFile = keystoreProperties.getProperty("storeFile")
        ?.takeIf { it.isNotBlank() }
        ?.let { file(it) }
    doLast {
        if (!propertiesFile.exists()) {
            throw GradleException(
                "Release signing missing: $propertiesFile does not exist. " +
                    "See docs/development.md, «Build and run» › «Android».",
            )
        }
        if (missingKeys.isNotEmpty()) {
            throw GradleException(
                "Release signing incomplete: $propertiesFile lacks $missingKeys. " +
                    "See docs/development.md, «Build and run» › «Android».",
            )
        }
        if (storeFile != null && !storeFile.isFile) {
            throw GradleException(
                "Release signing: the keystore $storeFile (storeFile in $propertiesFile, " +
                    "relative to android/app) does not exist. " +
                    "See docs/development.md, «Build and run» › «Android».",
            )
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }
    .configureEach { dependsOn(checkReleaseSigning) }
