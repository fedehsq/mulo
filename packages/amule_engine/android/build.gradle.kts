import java.io.IOException
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.time.Duration
import java.util.Properties
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import javax.inject.Inject

// The plugin's Android module. No buildscript: it is always built by the app's Gradle
// project, which brings the AGP and Kotlin versions (android/settings.gradle.kts).
plugins {
    id("com.android.library")
}

group = "amule.engine"
version = "1.0"

// ../amule_release.properties: the one source of the aMule version and the hashes. The
// binaries task below reads it, and the version reaches the Kotlin as
// BuildConfig.AMULE_VERSION (the first amule.conf's AppVersion, the bootstrap's User-Agent).
// Read before `configure`, which uses it right away.
val amuleRelease = Properties().apply {
    file("../amule_release.properties").inputStream().use { load(it) }
}

fun amuleRelease(key: String): String =
    (amuleRelease.getProperty(key) ?: throw GradleException("$key missing from amule_release.properties"))
        .replace("{version}", amuleRelease.getProperty("version"))

// `configure<LibraryExtension>` and not `android { }`: the `android` accessor is the
// old type's (com.android.build.gradle.LibraryExtension) as long as the host app keeps
// `android.newDsl=false`, and it is deprecated in AGP 9. The new DSL's type works in
// both cases.
configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "amule.engine"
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
            // The home sharing protocol fixtures, shared with amule_lan's Dart suite: JUnit
            // reads them as `protocol/...` from the classpath. A host app's build runs no test of
            // the plugin, and Gradle ignores the folder where it is missing.
            resources.directories.add("../../amule_lan/test/fixtures")
        }
    }

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        buildConfigField("String", "AMULE_VERSION", "\"${amuleRelease("version")}\"")
        // Android 10: below it, Process.isAlive/waitFor(timeout) crash the runner on
        // API 24-25 and the export through MediaStore.Downloads does not exist.
        minSdk = 29
    }
}

// No `kotlin-android` plugin: in AGP 9 Kotlin is built in, and if the host app keeps
// `android.builtInKotlin=false` (the default of Flutter 3.50's template) Flutter applies
// KGP to the plugins.
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Flutter's embedding already brings them, but the plugin uses them directly
    // (DefaultLifecycleObserver, ActivityCompat): declared, not inherited by chance. The
    // versions are those the embedding resolves today (`:amule_engine:dependencies`),
    // so as to raise nothing for the app hosting the plugin.
    implementation("androidx.lifecycle:lifecycle-common:2.7.0")
    implementation("androidx.core:core:1.13.1")
    testImplementation("junit:junit:4.13.2")
    // The framework's org.json, in JVM tests, is a stub that throws on every call.
    testImplementation("org.json:json:20180813")
}


// The engine binaries (amuled and amuleapi) do not travel in the package: ~27 MB, and
// not ours to redistribute. The build downloads them, for each variant, from the release
// written in ../amule_release.properties (the one source of version and hashes, also read
// by tool/engine_binaries.sh), verifies them by SHA-256, patches them for seccomp and
// hands them to AGP as generated jniLibs: they end up in the AAR as
// arm64-v8a/libamuled.so and libamuleapi.so. The archive stays in Gradle's cache
// (~/.gradle/caches/amule_engine/<version>/), verified again at every use: with it
// present the build does not go to the network, and a `flutter clean` does not discard it.
// The task hangs on the variant's jniLibs, not on preBuild: the JUnit tests do not need
// them and download nothing.
abstract class FetchAmuleBinaries : DefaultTask() {
    @get:Input
    abstract val url: Property<String>

    @get:Input
    abstract val sha256: Property<String>

    // Where the downloaded archive lives: not an input, it changes from machine to machine.
    @get:Internal
    abstract val cacheDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @get:Inject
    abstract val archives: ArchiveOperations

    @get:Inject
    abstract val fileSystem: FileSystemOperations

    @TaskAction
    fun fetch() {
        val archive = cachedArchive()
        fileSystem.delete { delete(outputDir) }
        val abiDir = outputDir.get().dir("arm64-v8a").asFile.apply { mkdirs() }
        val tree = archives.tarTree(archives.gzip(archive))
        for (binary in listOf("amuled", "amuleapi")) {
            val entries = tree.matching { include("*/$binary") }.files
            if (entries.size != 1) {
                throw GradleException("$binary not found (or not unique) in $archive: ${entries.size}")
            }
            val data = entries.single().readBytes()
            patchSeccomp(data, binary)
            File(abiDir, "lib$binary.so").apply {
                writeBytes(data)
                setExecutable(true, false)
            }
        }
    }

    // The archive from the cache if it is there and the hash matches, otherwise from the
    // network. Written to a .part and moved only once verified: an interrupted download
    // does not end up in the cache.
    private fun cachedArchive(): File {
        val expected = sha256.get()
        val file = cacheDir.get().file(url.get().substringAfterLast('/')).asFile
        if (file.isFile) {
            if (sha256Of(file) == expected) {
                logger.lifecycle("aMule: archive in cache, $file")
                return file
            }
            logger.warn("aMule: $file in cache does not match the hash, downloading it again")
        }
        file.parentFile.mkdirs()
        val part = File.createTempFile(file.name, ".part", file.parentFile)
        try {
            logger.lifecycle("aMule: downloading ${url.get()}")
            val client = HttpClient.newBuilder()
                .followRedirects(HttpClient.Redirect.NORMAL)
                .connectTimeout(Duration.ofSeconds(30))
                .build()
            // The request timeout covers only the wait for the headers, and connectTimeout
            // only the connection: a download that stalls halfway trips neither, and the
            // build would hang forever. The cap applies to the whole.
            val limitMinutes = 10L
            val pending = client.sendAsync(
                HttpRequest.newBuilder(URI(url.get())).timeout(Duration.ofSeconds(60)).build(),
                HttpResponse.BodyHandlers.ofFile(part.toPath()),
            )
            val response = try {
                pending.get(limitMinutes, TimeUnit.MINUTES)
            } catch (e: TimeoutException) {
                pending.cancel(true)
                throw GradleException(
                    "aMule: download of ${url.get()} not finished in $limitMinutes " +
                        "minutes, aborted. Retry, or put the archive in $file with hash $expected.",
                )
            } catch (e: ExecutionException) {
                throw (e.cause as? IOException) ?: e
            }
            if (response.statusCode() != 200) {
                throw GradleException("aMule: ${url.get()} answered ${response.statusCode()}")
            }
            val actual = sha256Of(part)
            if (actual != expected) {
                throw GradleException("aMule: SHA-256 of ${url.get()} is $actual, expected $expected")
            }
            Files.move(part.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
        } catch (e: IOException) {
            throw GradleException(
                "aMule: download of ${url.get()} failed (${e.message}). Without a network, " +
                    "put the archive in $file, with hash $expected.",
                e,
            )
        } finally {
            part.delete()
        }
        return file
    }

    private fun sha256Of(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    // Seccomp patch for Android ARM64's untrusted_app filter (it was Python in
    // tool/amule_binaries.sh, ported 1:1 so it runs on any machine with Gradle):
    // - in musl accept() uses __NR_accept (202, blocked: bionic uses accept4=242) with x4
    //   already zeroed (flags=0): mov x0, #202 becomes mov x0, #242;
    // - svc #0 becomes mov x0, #-38 (-ENOSYS) for the musl syscalls missing from the filter
    //   (set_robust_list=99, setgid=144, setuid=146, shmget=194, shmat=196, shmdt=197,
    //   fchmodat2=452).
    // Without the accept() pattern amuled dies of SIGSYS at the first incoming peer, only
    // on the phone: if it is missing (and the binary is not already patched) the build stops.
    private fun patchSeccomp(data: ByteArray, name: String) {
        val buf = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        val shoff = buf.getLong(40).toInt()
        val shentsize = buf.getShort(58).toInt() and 0xffff
        val shnum = buf.getShort(60).toInt() and 0xffff
        val shstrndx = buf.getShort(62).toInt() and 0xffff
        val shstrOff = buf.getLong(shoff + shstrndx * shentsize + 24).toInt()
        var textStart = -1
        var textEnd = -1
        for (i in 0 until shnum) {
            val sh = shoff + i * shentsize
            val nameStart = shstrOff + buf.getInt(sh)
            var nameEnd = nameStart
            while (data[nameEnd] != 0.toByte()) nameEnd++
            val section = String(data, nameStart, nameEnd - nameStart, Charsets.US_ASCII)
            if (section == ".text" && (buf.getLong(sh + 8) and 4L) != 0L) {
                textStart = buf.getLong(sh + 24).toInt()
                textEnd = textStart + buf.getLong(sh + 32).toInt()
                break
            }
        }
        if (textStart < 0) throw GradleException("$name: .text section not found")

        val acceptPattern = words(0xd2800006, 0xd2800005, 0xd2800004, 0x910003fd, 0xd2801940)
        val acceptPatched = words(0xd2800006, 0xd2800005, 0xd2800004, 0x910003fd, 0xd2801e40)
        val idx = indexOf(data, acceptPattern, textStart, textEnd)
        if (idx != -1) {
            acceptPatched.copyInto(data, idx)
        } else if (indexOf(data, acceptPatched, textStart, textEnd) == -1) {
            throw GradleException("$name: accept() pattern not found and binary not already patched")
        }

        val blocked = setOf(99, 144, 146, 194, 196, 197, 452)
        for (off in textStart until textEnd step 4) {
            if (buf.getInt(off) != 0xd4000001L.toInt()) continue
            for (back in 1 until 30) {
                val prev = buf.getInt(off - back * 4)
                if ((prev and 0x7fe0001f) == 0x52800008) {
                    if (((prev ushr 5) and 0xffff) in blocked) buf.putInt(off, 0x928004a0L.toInt())
                    break
                }
            }
        }
    }

    private fun words(vararg values: Long): ByteArray {
        val buf = ByteBuffer.allocate(values.size * 4).order(ByteOrder.LITTLE_ENDIAN)
        values.forEach { buf.putInt(it.toInt()) }
        return buf.array()
    }

    private fun indexOf(data: ByteArray, pattern: ByteArray, from: Int, to: Int): Int {
        outer@ for (i in from..to - pattern.size) {
            for (j in pattern.indices) if (data[i + j] != pattern[j]) continue@outer
            return i
        }
        return -1
    }
}

androidComponents {
    onVariants { variant ->
        val fetch = tasks.register<FetchAmuleBinaries>(
            "fetchAmuleBinaries${variant.name.replaceFirstChar { it.uppercase() }}",
        ) {
            url.set(amuleRelease("url").replace("{file}", amuleRelease("linux-arm64.file")))
            sha256.set(amuleRelease("linux-arm64.sha256"))
            cacheDir.set(File(gradle.gradleUserHomeDir, "caches/amule_engine/${amuleRelease("version")}"))
        }
        variant.sources.jniLibs?.addGeneratedSourceDirectory(fetch, FetchAmuleBinaries::outputDir)
    }
}
