import 'env.dart';

/// What the app's licence page adds to the Dart packages Flutter lists by
/// itself: the code the app ships that is not a Dart package — the app's own
/// licence, the aMule engine, the preview's native libraries, the TV's Media3,
/// the font.
///
/// The files are `mulo_shared`'s, in `assets/licenses/` (its README says where
/// each comes from); `bootstrap()` hands them to Flutter's `LicenseRegistry`.
/// A guard keeps this table and that folder equal, file for file.
const String licensesAssetDir = 'packages/mulo_shared/assets/licenses';

/// One or more files, shown under each of [packages] on the licence page.
class ThirdPartyLicense {
  const ThirdPartyLicense(this.packages, this.files);

  final List<String> packages;

  /// Paths relative to [licensesAssetDir].
  final List<String> files;
}

/// The libraries `player/NOTICE` lists, on one platform or another: the
/// notice is shown under each of them.
const List<String> _playerLibraries = [
  'libmpv',
  'FFmpeg',
  'libass',
  'FreeType',
  'FriBidi',
  'HarfBuzz',
  'dav1d',
  'libxml2',
  'Mbed TLS',
  'uchardet',
  'libpng',
  'zlib',
  'libjxl',
  'libvpl',
  'libbs2b',
  'libwebp',
  'zimg',
  'libsoxr',
  'Speex',
  'libmysofa',
  'shaderc',
  'glslang',
  'SPIRV-Tools',
  'SPIRV-Cross',
  'bzip2',
  'GNU libiconv',
  'MuJS',
  'nv-codec-headers',
  'AMF headers',
  'ANGLE',
  'SwiftShader',
  'Vulkan Loader',
];

const List<ThirdPartyLicense> thirdPartyLicenses = [
  ThirdPartyLicense([Env.appName], ['SOURCE.txt', 'texts/GPL-3.0.txt']),
  // On Android the APK carries the Linux arm64 static build, whose libraries
  // are these; the macOS and Windows builds carry their own files next to the
  // engine. Labelled by build on every platform rather than shown per
  // platform: the UI asks no platform question, and on a desktop an
  // unlabelled list would claim the Android build's libraries as its own.
  ThirdPartyLicense(
    ['aMule (Android build)'],
    [
      'amule/LICENSE.md',
      'amule/THIRDPARTY.md',
      'amule/android/alpine-packages.tsv',
      'amule/android/cryptopp/License.txt',
      'amule/android/libupnp/COPYING',
      'amule/android/wxwidgets/licence.txt',
      'amule/android/wxwidgets/licendoc.txt',
      'amule/android/wxwidgets/preamble.txt',
      'amule/android/wxwidgets/lgpl.txt',
      'amule/android/wxwidgets/gpl.txt',
    ],
  ),
  // The iOS engine is built by this repository from aMule's source, with the
  // libraries it links statically (packages/amule_engine/tool/engine_ios.sh):
  // their licences are these, and SOURCE.txt says where its source is.
  ThirdPartyLicense(
    ['aMule (iOS build)'],
    [
      'amule/LICENSE.md',
      'amule/THIRDPARTY.md',
      'amule/ios/wxwidgets/licence.txt',
      'amule/ios/wxwidgets/licendoc.txt',
      'amule/ios/wxwidgets/preamble.txt',
      'amule/ios/wxwidgets/lgpl.txt',
      'amule/ios/wxwidgets/gpl.txt',
      // wxBase's builtin regex is PCRE2, linked into both frameworks.
      'amule/ios/pcre2/LICENCE.md',
      'amule/ios/cryptopp/License.txt',
      'amule/ios/boost/LICENSE_1_0.txt',
    ],
  ),
  // SOURCE.txt says where the desktop builds keep their own licence files.
  ThirdPartyLicense(['aMule (macOS and Windows builds)'], ['SOURCE.txt']),
  ThirdPartyLicense(_playerLibraries, ['player/NOTICE']),
  ThirdPartyLicense(['libmpv'], ['player/mpv-Copyright', 'texts/LGPL-2.1.txt']),
  // FFmpeg is built with --enable-version3: LGPL 3.0, which is the GPL 3.0
  // with additional permissions, so both texts.
  ThirdPartyLicense(
    ['FFmpeg'],
    ['player/ffmpeg-LICENSE.md', 'texts/LGPL-3.0.txt', 'texts/GPL-3.0.txt'],
  ),
  ThirdPartyLicense(['libass'], ['player/libass-COPYING']),
  ThirdPartyLicense(
    ['FreeType'],
    ['player/freetype-LICENSE.TXT', 'player/freetype-FTL.TXT'],
  ),
  ThirdPartyLicense(['FriBidi'], ['player/fribidi-COPYING']),
  ThirdPartyLicense(['HarfBuzz'], ['player/harfbuzz-COPYING']),
  ThirdPartyLicense(['dav1d'], ['player/dav1d-COPYING']),
  ThirdPartyLicense(['libxml2'], ['player/libxml2-Copyright']),
  ThirdPartyLicense(['Mbed TLS'], ['player/mbedtls-LICENSE']),
  ThirdPartyLicense(['uchardet'], ['player/uchardet-COPYING']),
  ThirdPartyLicense(['libpng'], ['player/libpng-LICENSE']),
  ThirdPartyLicense(['zlib'], ['player/zlib-LICENSE']),
  ThirdPartyLicense(
    ['libjxl'],
    ['player/libjxl-LICENSE', 'player/libjxl-PATENTS'],
  ),
  ThirdPartyLicense(['libvpl'], ['player/libvpl-LICENSE']),
  ThirdPartyLicense(['libbs2b'], ['player/libbs2b-COPYING']),
  ThirdPartyLicense(
    ['libwebp'],
    ['player/libwebp-COPYING', 'player/libwebp-PATENTS'],
  ),
  ThirdPartyLicense(['zimg'], ['player/zimg-COPYING']),
  ThirdPartyLicense(['libsoxr'], ['player/soxr-LICENCE', 'texts/LGPL-2.1.txt']),
  ThirdPartyLicense(['Speex'], ['player/speex-COPYING']),
  ThirdPartyLicense(['libmysofa'], ['player/libmysofa-LICENSE']),
  ThirdPartyLicense(['shaderc'], ['player/shaderc-LICENSE']),
  ThirdPartyLicense(['glslang'], ['player/glslang-LICENSE.txt']),
  ThirdPartyLicense(['SPIRV-Tools'], ['player/spirv-tools-LICENSE']),
  ThirdPartyLicense(['SPIRV-Cross'], ['player/spirv-cross-LICENSE']),
  ThirdPartyLicense(['bzip2'], ['player/bzip2-LICENSE']),
  ThirdPartyLicense(['GNU libiconv'], ['texts/LGPL-2.1.txt']),
  ThirdPartyLicense(['MuJS'], ['player/mujs-COPYING']),
  ThirdPartyLicense(
    ['nv-codec-headers'],
    ['player/nv-codec-headers-nvEncodeAPI.h-header.txt'],
  ),
  ThirdPartyLicense(['AMF headers'], ['player/amf-LICENSE.txt']),
  ThirdPartyLicense(['ANGLE'], ['player/angle-LICENSE']),
  ThirdPartyLicense(['SwiftShader'], ['player/swiftshader-LICENSE.txt']),
  ThirdPartyLicense(['Vulkan Loader'], ['player/vulkan-loader-LICENSE.txt']),
  // The TV's player: shown here as aMule's Android build is, labelled by
  // build, on every platform (one set of texts for both apps).
  ThirdPartyLicense(
    ['Media3 (TV build)', 'Guava (TV build)'],
    ['media3/components.txt', 'texts/Apache-2.0.txt'],
  ),
  ThirdPartyLicense(['Plus Jakarta Sans'], ['font/OFL.txt']),
];
