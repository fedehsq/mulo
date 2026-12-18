# Licences shipped with the apps

The licence texts and notices of the code the release artifacts carry, in one
place. Every artifact ships them:

- the phone app shows them on its licence page (Settings, at the bottom),
  next to the Dart packages' that Flutter lists by itself — the table is
  `apps/mulo/lib/config/third_party_licenses.dart`;
- both APKs carry this folder among their assets (`mulo_shared` declares it);
  the TV app has no screen that shows them yet;
- the macOS DMG has it as `Licenses/`, next to `Mulo.app`, with the
  repository's `LICENSE` and `NOTICE` and, in `amule/macos/`, the files of
  aMule's macOS build (`tool/macos_dmg.sh`); the Windows zip and the
  installer, built from the same folder, as `licenses\`, next to `Mulo.exe`,
  with `LICENSE` and `NOTICE`, while aMule's Windows files are in
  `bin\licenses\` (`.github/workflows/release.yml`). This `README.md` is for
  developers and is left out of every artifact.

`SOURCE.txt` says where the source of each GPL and LGPL part is.

## Where each file comes from

Fetched on 2026-11-28, verbatim. Where the shipped version is known the file
was read at that version's tag; elsewhere from the default branch on that
date, marked *branch* below (the library versions in the Android and macOS
builds are not recorded in `player/NOTICE`).

| File | Source |
|------|--------|
| `texts/GPL-3.0.txt` | the repository's `LICENSE` (kept equal by a guard) |
| `texts/LGPL-2.1.txt` | https://www.gnu.org/licenses/old-licenses/lgpl-2.1.txt |
| `texts/LGPL-3.0.txt` | https://www.gnu.org/licenses/lgpl-3.0.txt |
| `texts/Apache-2.0.txt` | https://www.apache.org/licenses/LICENSE-2.0.txt, fetched on 2026-12-06 |
| `media3/components.txt` | written for this folder on 2026-12-06: the `androidx.media3` and Guava artifacts on the TV's release runtime classpath (`./gradlew :app:dependencies --configuration releaseRuntimeClasspath` in `apps/tv/android`), Media3 pinned with `strictly` in `apps/tv/android/app/build.gradle.kts`. All Apache-2.0; none of the artifacts (`.aar`, `.jar`) nor the two repositories carries a NOTICE file, so there is none to copy |
| `font/OFL.txt` | `apps/shared/assets/fonts/OFL.txt` (kept equal by a guard) |
| `amule/LICENSE.md`, `amule/THIRDPARTY.md`, `amule/android/` | aMule 3.2.0's `aMule-3.2.0-Linux-arm64-static.tar.gz`, the archive Android's build uses (pinned by SHA-256 in `packages/amule_engine/amule_release.properties`): its `LICENSE.md`, `THIRDPARTY.md` and `licenses/`. The macOS and Windows archives carry the same two files and their own `licenses/`, which the build copies next to the engine (`packages/amule_engine/tool/engine_binaries.sh`) |
| `amule/ios/` | the archives the iOS engine is built from, pinned by SHA-256 in `packages/amule_engine/amule_release.properties` (`ios-src.*`), fetched on 2026-12-06: `wxwidgets/` is `docs/licence.txt`, `licendoc.txt`, `preamble.txt`, `lgpl.txt` and `gpl.txt` of `wxWidgets-3.3.4.tar.bz2`; `pcre2/LICENCE.md` is wxWidgets' `3rdparty/pcre/LICENCE.md` (the PCRE2 that wxBase builds as its regex library, linked into both frameworks); `cryptopp/License.txt` is from `cryptopp890.zip` (Crypto++ 8.9.0); `boost/LICENSE_1_0.txt` from `boost-1.92.0-b2-nodocs.tar.xz`. The wxWidgets and Crypto++ texts are the same as the Android build's, kept apart because they are another build's. aMule's own texts are `amule/LICENSE.md` and `amule/THIRDPARTY.md`, equal to the source release's `LICENSE.md` and `docs/THIRDPARTY.md` (`aMule-3.2.0-src.tar.gz`) |
| `player/NOTICE` | `packages/amule_player/NOTICE` (kept equal by a guard) |
| `player/mpv-Copyright` | https://github.com/mpv-player/mpv, `Copyright`, tag v0.36.0 |
| `player/ffmpeg-LICENSE.md` | https://github.com/FFmpeg/FFmpeg, `LICENSE.md`, *branch* |
| `player/libass-COPYING` | https://github.com/libass/libass, `COPYING`, *branch* |
| `player/freetype-FTL.TXT`, `player/freetype-LICENSE.TXT` | https://github.com/freetype/freetype, `docs/FTL.TXT` and `LICENSE.TXT`, *branch* |
| `player/fribidi-COPYING` | https://github.com/fribidi/fribidi, `COPYING`, tag v1.0.13 |
| `player/harfbuzz-COPYING` | https://github.com/harfbuzz/harfbuzz, `COPYING`, *branch* |
| `player/dav1d-COPYING` | https://code.videolan.org/videolan/dav1d, `COPYING`, *branch* |
| `player/libxml2-Copyright` | https://gitlab.gnome.org/GNOME/libxml2, `Copyright`, *branch* |
| `player/mbedtls-LICENSE` | https://github.com/Mbed-TLS/mbedtls, `LICENSE`, *branch* |
| `player/uchardet-COPYING` | https://gitlab.freedesktop.org/uchardet/uchardet, `COPYING` (the MPL 1.1 text), *branch* |
| `player/libpng-LICENSE` | https://github.com/pnggroup/libpng, `LICENSE`, branch libpng16 |
| `player/zlib-LICENSE` | https://github.com/madler/zlib, `LICENSE`, tag v1.2.13 |
| `player/libjxl-LICENSE`, `player/libjxl-PATENTS` | https://github.com/libjxl/libjxl, *branch* |
| `player/libvpl-LICENSE` | https://github.com/intel/libvpl, `LICENSE`, *branch* |
| `player/libbs2b-COPYING` | https://github.com/alexmarsev/libbs2b, `COPYING`, *branch* |
| `player/libwebp-COPYING`, `player/libwebp-PATENTS` | https://github.com/webmproject/libwebp, *branch* |
| `player/zimg-COPYING` | https://github.com/sekrit-twc/zimg, `COPYING`, *branch* |
| `player/soxr-LICENCE` | https://github.com/chirlu/soxr, `LICENCE`, *branch* (the LGPL 2.1 text it refers to is `texts/LGPL-2.1.txt`) |
| `player/speex-COPYING` | https://github.com/xiph/speex, `COPYING`, *branch* |
| `player/libmysofa-LICENSE` | https://github.com/hoene/libmysofa, `LICENSE`, *branch* |
| `player/shaderc-LICENSE` | https://github.com/google/shaderc, `LICENSE`, *branch* |
| `player/glslang-LICENSE.txt` | https://github.com/KhronosGroup/glslang, `LICENSE.txt`, tag 13.0.0 |
| `player/spirv-tools-LICENSE` | https://github.com/KhronosGroup/SPIRV-Tools, `LICENSE`, *branch* |
| `player/spirv-cross-LICENSE` | https://github.com/KhronosGroup/SPIRV-Cross, `LICENSE`, *branch* |
| `player/bzip2-LICENSE` | https://sourceware.org/git/bzip2.git, `LICENSE`, tag bzip2-1.0.8 |
| `player/mujs-COPYING` | https://github.com/ArtifexSoftware/mujs, `COPYING`, *branch* |
| `player/nv-codec-headers-nvEncodeAPI.h-header.txt` | https://github.com/FFmpeg/nv-codec-headers, the licence comment at the top of `include/ffnvcodec/nvEncodeAPI.h` (the repository has no licence file), *branch*: its copyright years are later than the 2023 Windows build's |
| `player/amf-LICENSE.txt` | https://github.com/GPUOpen-LibrariesAndSDKs/AMF, `LICENSE.txt`, *branch* |
| `player/angle-LICENSE` | https://github.com/google/angle, `LICENSE`, *branch* |
| `player/swiftshader-LICENSE.txt` | https://github.com/google/swiftshader, `LICENSE.txt`, *branch* |
| `player/vulkan-loader-LICENSE.txt` | https://github.com/KhronosGroup/Vulkan-Loader, `LICENSE.txt`, *branch* |

GNU libiconv (Windows) is under the GNU LGPL, version not found in the binary:
`texts/LGPL-2.1.txt` is the text of the current libiconv's licence (LGPL 2.1
or later), assumed, not verified. Not here: what `player/NOTICE` lists as not
verified (liblzma, Highway, Brotli, ANGLE's and SwiftShader's `third_party/`),
and Microsoft's `d3dcompiler_47.dll`, under Microsoft's terms.
