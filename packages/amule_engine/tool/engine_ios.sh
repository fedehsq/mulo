#!/usr/bin/env bash
#
# The engine for iOS, built from source. aMule publishes no iOS artefact, and
# iOS lets no app start a child process, so amuled and amuleapi become two
# dynamic frameworks that the app loads and runs on threads of its own:
# AmuleDaemon (exports amuled_main, amuled_save_now) and AmuleApi (exports
# amuleapi_main). Two and not one: linked into one image the two programs
# clash on about 290 strong symbols (two wxApps, two loggers), so each carries
# its own copy of wxBase, Crypto++ and aMule's common code.
#
# Everything comes from ../amule_release.properties: aMule's source release
# at the same `version` as the other platforms, wxWidgets, Crypto++ and the
# Boost headers, each pinned by SHA-256 (ios-src.*); and the artefact's own
# name, revision and hashes (ios.*, ios-daemon.*, ios-api.*). The patches are
# in ios_patches/, applied in order.
#
#   engine_ios.sh build <output folder>
#       downloads the sources (if missing), builds wxBase, Crypto++ and aMule
#       for the device (arm64) and the Simulator (arm64), links the two
#       frameworks, joins each into an XCFramework and writes into the folder:
#       AmuleDaemon.xcframework.zip, AmuleApi.xcframework.zip (what SwiftPM
#       downloads: their SHA-256 is the binary target's checksum), the source
#       archive (the GPL's corresponding source: the four upstream archives,
#       the patches, this script and the properties file) and SHA256SUMS. It
#       says whether the two zips equal the hashes pinned in the properties.
#       Needs Xcode (iOS SDK 26 or later), cmake and ninja (brew install
#       cmake ninja), make, curl, patch, zip and python3. About five minutes
#       on an M-series Mac, plus the first download (about 107 MB).
#   engine_ios.sh check <output folder>
#       fails unless the two zips there equal the pinned hashes: the release
#       workflow publishes only an artefact the properties already name.
#   engine_ios.sh install-local <output folder> [<Swift package folder>]
#       for development, before an artefact is published or to try a patch:
#       unzips the two XCFrameworks into <Swift package folder>/LocalEngine
#       (default: the plugin's ios/amule_engine), which is not committed. The
#       plugin's Package.swift takes the engine from there, by path, when the
#       environment has AMULE_ENGINE_IOS_LOCAL=1, and otherwise from the
#       release URL with the checksum. An environment variable and not the
#       folder's presence: SwiftPM caches a manifest's result by its content
#       and its environment, so a manifest that looks at the disk keeps the
#       first answer after the folder appears or goes.
#
# The sources are cached in $AMULE_ENGINE_CACHE if set, otherwise
# ~/Library/Caches/amule_engine, under <version>/ios-src, and verified at
# every use. The build happens in $AMULE_IOS_WORK if set, otherwise
# <cache>/<version>/ios-build, emptied first: every build starts from the
# archives. Downloaded sources are extracted there, each in its own folder.
# Paths with spaces are not supported (the cache, the work folder, the
# output): the compiler flags and the link line are built as words.
#
# The output is meant to be reproducible with the same Xcode: build paths are
# mapped away (-ffile-prefix-map), __DATE__ is the source release's date
# (SOURCE_DATE_EPOCH), static archives carry no dates (ZERO_AR_DATE) and the
# zips are written with fixed dates, order and permissions.
set -euo pipefail

tool="$(cd "$(dirname "$0")" && pwd)"
plugin="$(cd "${tool}/.." && pwd)"
props="${plugin}/amule_release.properties"
patches="${tool}/ios_patches"

# iOS 26 is the app's minimum (docs/plans/ios.md, section 13).
deployment_target=26.0

prop() {
  local value
  value="$(sed -n "s/^$1=//p" "${props}")"
  if [[ -z "${value}" ]]; then
    echo "error: $1 missing in ${props}" >&2
    exit 1
  fi
  local version revision
  version="$(sed -n 's/^version=//p' "${props}")"
  revision="$(sed -n 's/^ios.revision=//p' "${props}")"
  value="${value//\{version\}/${version}}"
  echo "${value//\{revision\}/${revision}}"
}

version="$(prop version)"
revision="$(prop ios.revision)"
if [[ -n "${AMULE_ENGINE_CACHE:-}" ]]; then
  cache="${AMULE_ENGINE_CACHE}/${version}"
else
  cache="${HOME}/Library/Caches/amule_engine/${version}"
fi

sha256_of() {
  shasum -a 256 "$1" | cut -d' ' -f1
}

# A source archive, from the cache or from the network, verified against its
# pinned hash; moved into the cache only once verified.
source_archive() {
  local name="$1" url
  if [[ "${name}" == amule ]]; then
    url="$(prop url)"
    url="${url//\{file\}/$(prop ios-src.amule.file)}"
  else
    url="$(prop "ios-src.${name}.url")"
  fi
  local sha file
  sha="$(prop "ios-src.${name}.sha256")"
  file="${cache}/ios-src/${url##*/}"
  mkdir -p "${cache}/ios-src"
  if [[ -f "${file}" ]]; then
    if [[ "$(sha256_of "${file}")" == "${sha}" ]]; then
      echo "${file}"
      return
    fi
    echo "iOS engine: ${file} does not match its hash, downloading it again" >&2
  fi
  echo "iOS engine: downloading ${url}" >&2
  part="$(mktemp "${cache}/ios-src/.${url##*/}.XXXXXX")"
  trap 'rm -f "${part}"' EXIT
  curl -fsSL --retry 2 -o "${part}" "${url}" >&2
  local actual
  actual="$(sha256_of "${part}")"
  if [[ "${actual}" != "${sha}" ]]; then
    echo "error: SHA-256 of ${url##*/} is ${actual}, expected ${sha}" >&2
    exit 1
  fi
  mv -f "${part}" "${file}"
  trap - EXIT
  echo "${file}"
}

# Extracts an archive into a folder of its own and prints the folder holding
# the sources: the archive's single top-level folder, or the folder itself
# when the archive has none (Crypto++'s zip).
extract() {
  local archive="$1" dest="$2"
  mkdir -p "${dest}"
  case "${archive}" in
    *.zip) unzip -q "${archive}" -d "${dest}" ;;
    *) tar -xf "${archive}" -C "${dest}" ;;
  esac
  local entries=("${dest}"/*)
  if [[ ${#entries[@]} -eq 1 && -d "${entries[0]}" ]]; then
    echo "${entries[0]}"
  else
    echo "${dest}"
  fi
}

require() {
  local missing=()
  for command in xcrun xcodebuild cmake ninja make curl patch zip unzip shasum python3; do
    command -v "${command}" >/dev/null 2>&1 || missing+=("${command}")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "error: missing ${missing[*]} (cmake and ninja: brew install cmake ninja)" >&2
    exit 1
  fi
}

# One platform: wxBase, Crypto++, aMule, then the two frameworks.
build_platform() {
  local platform="$1"
  local sdk_name triple wx_ios plist_platform
  case "${platform}" in
    device)
      sdk_name=iphoneos
      triple="arm64-apple-ios${deployment_target}"
      wx_ios=--with-iphone
      plist_platform=iPhoneOS
      ;;
    simulator)
      sdk_name=iphonesimulator
      triple="arm64-apple-ios${deployment_target}-simulator"
      wx_ios=--with-iphonesimulator
      plist_platform=iPhoneSimulator
      ;;
  esac
  local sdk clang clangxx
  sdk="$(xcrun --sdk "${sdk_name}" --show-sdk-path)"
  clang="$(xcrun --sdk "${sdk_name}" -f clang)"
  clangxx="$(xcrun --sdk "${sdk_name}" -f clang++)"
  local b="${work}/build/${platform}"
  mkdir -p "${b}"
  # The build folder and the SDK's path are mapped away, so __FILE__ in an
  # assertion does not carry them into the binary.
  local cc_flags="-target ${triple} -isysroot ${sdk} -ffile-prefix-map=${work}=/amule-ios -ffile-prefix-map=${sdk}=/SDK"

  echo "iOS engine: ${platform}: wxBase" >&2
  # --disable-gui builds the macOS base, not the iOS one: __WXOSX_IPHONE__ is
  # forced by hand (an unofficial configuration, docs/vendor/ios.md). Without
  # -isysroot in CC configure's first link fails on -lSystem. Without
  # --without-subdirs `make` also builds wxrc, which links AppKit and fails.
  mkdir -p "${b}/wx"
  (
    cd "${b}/wx"
    "${wx_src}/configure" "${wx_ios}" --disable-gui --disable-shared --without-subdirs \
      --with-macosx-sdk="${sdk}" --with-macosx-version-min="${deployment_target}" \
      --host=aarch64-apple-darwin --build="aarch64-apple-darwin$(uname -r)" \
      --without-libtiff --without-liblzma \
      CC="${clang} ${cc_flags}" CXX="${clangxx} ${cc_flags}" \
      CPPFLAGS=-D__WXOSX_IPHONE__=1 > configure.log 2>&1 \
      || { tail -40 configure.log >&2; exit 1; }
    make -j"${jobs}" > make.log 2>&1 || { tail -40 make.log >&2; exit 1; }
  )
  local wx_lib
  for wx_lib in wx_baseu wx_baseu_net wx_baseu_xml wxregexu; do
    if [[ ! -f "${b}/wx/lib/lib${wx_lib}-3.3-aarch64-apple-darwin.a" ]]; then
      echo "error: ${platform}: lib${wx_lib} not built" >&2
      exit 1
    fi
  done

  echo "iOS engine: ${platform}: Crypto++" >&2
  cp -R "${cryptopp_src}" "${b}/cryptopp"
  make -C "${b}/cryptopp" -j"${jobs}" static CXX="${clangxx}" \
    CXXFLAGS="${cc_flags} -O2 -DNDEBUG -fPIC" > "${b}/cryptopp.log" 2>&1 \
    || { tail -40 "${b}/cryptopp.log" >&2; exit 1; }
  mkdir -p "${b}/inc"
  ln -sfn "${b}/cryptopp" "${b}/inc/cryptopp"

  echo "iOS engine: ${platform}: aMule" >&2
  # wx-config as aMule's CMake expects it, minus what iOS does not have:
  # wxBase built this way names the macOS frameworks, and the regex library by
  # a name CMake re-roots into the SDK and does not find.
  cat > "${b}/wx-config" <<WX
#!/usr/bin/env bash
out="\$("${b}/wx/wx-config" "\$@")"
for f in AppKit IOKit CoreServices System ApplicationServices Carbon; do out="\${out//-framework \$f/}"; done
out="\${out//-lwxregexu-3.3-aarch64-apple-darwin/${b}/wx/lib/libwxregexu-3.3-aarch64-apple-darwin.a}"
case " \$* " in *--cxxflags*|*--cppflags*) out="\${out} -D__WXOSX_IPHONE__=1";; esac
echo "\${out}"
WX
  chmod +x "${b}/wx-config"
  # Boost is used header-only (Asio, Beast): a config that names the headers.
  mkdir -p "${b}/boost-config"
  cat > "${b}/boost-config/BoostConfig.cmake" <<BC
set(Boost_FOUND TRUE)
set(Boost_VERSION ${boost_version})
set(Boost_INCLUDE_DIRS "${boost_src}")
set(Boost_LIBRARIES "")
BC
  printf 'set(PACKAGE_VERSION %s)\nset(PACKAGE_VERSION_COMPATIBLE TRUE)\n' "${boost_version}" \
    > "${b}/boost-config/BoostConfigVersion.cmake"
  # CMAKE_SYSTEM_NAME=iOS re-roots every find_* into the SDK: BOTH lets
  # FindwxWidgets find wx's own headers. The daemon and amuleapi only; what
  # needs a library iOS lacks, or a child process, is off; mmap I/O is off
  # (its SIGBUS handler would be the whole app's), and so is fallocate, which
  # CMake's try-compile wrongly detects when it builds a static library.
  mkdir -p "${b}/amule"
  (
    cd "${b}/amule"
    cmake -G Ninja "${amule_src}" \
      -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="${sdk_name}" -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET="${deployment_target}" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_MACOSX_BUNDLE=OFF \
      -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
      -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
      -DCMAKE_C_COMPILER="${clang}" -DCMAKE_CXX_COMPILER="${clangxx}" \
      -DCMAKE_C_FLAGS="${cc_flags}" \
      -DCMAKE_CXX_FLAGS="${cc_flags} -I${b}/inc -I${work}/compat -I${boost_src} -DAMULE_IOS_LIBRARY -D__WXOSX_IPHONE__=1" \
      -DBUILD_MONOLITHIC=NO -DBUILD_DAEMON=YES -DBUILD_AMULEAPI=YES -DBUILD_ED2K=NO \
      -DBUILD_REMOTEGUI=OFF -DBUILD_AMULECMD=OFF -DBUILD_WEBSERVER=OFF \
      -DENABLE_UPNP=NO -DENABLE_IP2COUNTRY=NO -DENABLE_NLS=NO -DENABLE_BFD=NO -DENABLE_QUIC=NO \
      -DENABLE_VERSION_CHECK=NO -DENABLE_MMAP=OFF \
      -DHAVE_FALLOCATE=0 -DHAVE_POSIX_FALLOCATE=0 \
      -DwxWidgets_CONFIG_EXECUTABLE="${b}/wx-config" -DwxWidgets_USE_STATIC=ON \
      -DBoost_DIR="${b}/boost-config" \
      -DCRYPTOPP_INCLUDE_DIR="${b}/inc" -DCRYPTOPP_INCLUDE_PREFIX=cryptopp \
      -DCRYPTOPP_VERSION="${cryptopp_version}" -DCRYPTOPP_LIBRARY="${b}/cryptopp/libcryptopp.a" \
      > cmake.log 2>&1 || { tail -40 cmake.log >&2; exit 1; }
    # The two executables do not link — the patches turn their `main` into an
    # entry point — and are linked below as frameworks, from the same objects.
    # Any other failure is a real one.
    ninja -k 0 > ninja.log 2>&1 || true
    local failed
    failed="$(sed -n 's/^FAILED: \(\[[^]]*\] \)\{0,1\}\([^ ]*\).*/\2/p' ninja.log | LC_ALL=C sort -u | tr '\n' ' ')"
    if [[ -n "${failed}" && "${failed}" != "src/amuled src/webapi/amuleapi " ]]; then
      echo "error: ${platform}: failed: ${failed}" >&2
      grep -E 'error:' ninja.log | head -40 >&2
      exit 1
    fi
  )

  echo "iOS engine: ${platform}: frameworks" >&2
  link_framework "${platform}" "${plist_platform}" src/amuled AmuleDaemon amuled_main amuled_save_now
  link_framework "${platform}" "${plist_platform}" src/webapi/amuleapi AmuleApi amuleapi_main
}

# Links a CMake executable target as a dynamic framework, from the very link
# line CMake would have used, exporting only the entry points named.
link_framework() {
  local platform="$1" plist_platform="$2" target="$3" name="$4"
  shift 4
  local out="${work}/frameworks/${platform}/${name}.framework"
  rm -rf "${out}"
  mkdir -p "${out}"
  local exports="" symbol
  for symbol in "$@"; do
    exports="${exports} -Wl,-exported_symbol,_${symbol}"
  done
  local command
  command="$(cd "${work}/build/${platform}/amule" && ninja -t commands "${target}" | tail -1)"
  if [[ "${command}" != *"-o ${target} "* ]]; then
    echo "error: ${platform}: no link line for ${target}" >&2
    exit 1
  fi
  command="${command/-o ${target} / -dynamiclib -o ${out}/${name} -install_name @rpath/${name}.framework/${name}${exports} -Wl,-dead_strip -Wl,-S }"
  (cd "${work}/build/${platform}/amule" && eval "${command}")
  cat > "${out}/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>${name}</string>
	<key>CFBundleIdentifier</key>
	<string>amule.engine.ios.${name}</string>
	<key>CFBundleName</key>
	<string>${name}</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>${version}</string>
	<key>CFBundleVersion</key>
	<string>${revision}</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>${plist_platform}</string>
	</array>
	<key>MinimumOSVersion</key>
	<string>${deployment_target}</string>
</dict>
</plist>
PL
  check_framework "${out}/${name}" "${platform}" "$@"
}

# What the app relies on, checked before anything is packaged: the binary is
# for this platform and iOS version, and exports its entry points and nothing
# else — the rest of aMule, wx and Crypto++ stays private to the framework.
check_framework() {
  local binary="$1" platform="$2"
  shift 2
  local expected actual
  expected="$(printf '_%s\n' "$@" | LC_ALL=C sort)"
  actual="$(nm -gU "${binary}" | awk '{print $NF}' | LC_ALL=C sort)"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "error: ${binary} exports ${actual//$'\n'/ }, expected ${expected//$'\n'/ }" >&2
    exit 1
  fi
  local build_platform="IOS"
  [[ "${platform}" == simulator ]] && build_platform="IOSSIMULATOR"
  local build_version
  build_version="$(vtool -show-build "${binary}")"
  if ! grep -q "platform ${build_platform}$" <<<"${build_version}" \
    || ! grep -q "minos ${deployment_target}$" <<<"${build_version}"; then
    echo "error: ${binary} is not built for ${build_platform} ${deployment_target}:" >&2
    echo "${build_version}" >&2
    exit 1
  fi
}

# Two frameworks in one process share the Objective-C runtime, where an
# exported-symbols list protects nothing: a class defined by both would be
# picked by the runtime silently.
check_objc_classes() {
  local platform="$1"
  local daemon api
  daemon="$(nm -U "${work}/frameworks/${platform}/AmuleDaemon.framework/AmuleDaemon" | sed -n 's/.*_OBJC_CLASS_[$]_//p' | LC_ALL=C sort -u)"
  api="$(nm -U "${work}/frameworks/${platform}/AmuleApi.framework/AmuleApi" | sed -n 's/.*_OBJC_CLASS_[$]_//p' | LC_ALL=C sort -u)"
  local both
  both="$(LC_ALL=C comm -12 <(echo "${daemon}") <(echo "${api}") | sed '/^$/d')"
  if [[ -n "${both}" ]]; then
    echo "error: ${platform}: Objective-C classes in both frameworks: ${both}" >&2
    exit 1
  fi
}

# A zip with the same bytes for the same files: fixed dates and permissions,
# sorted entries, no extra attributes.
deterministic_zip() {
  local folder="$1" entry="$2" zip_file="$3"
  find "${folder}/${entry}" -exec touch -h -t 200001010000 {} +
  find "${folder}/${entry}" -type d -exec chmod 755 {} +
  find "${folder}/${entry}" -type f -perm +111 -exec chmod 755 {} +
  find "${folder}/${entry}" -type f ! -perm +111 -exec chmod 644 {} +
  rm -f "${zip_file}"
  (cd "${folder}" && find "${entry}" | LC_ALL=C sort | zip -q -X -D -@ "${zip_file}")
}

build() {
  local out="${1:?missing the output folder}"
  require
  mkdir -p "${out}"
  out="$(cd "${out}" && pwd)"
  jobs="$(sysctl -n hw.ncpu)"
  work="${AMULE_IOS_WORK:-${cache}/ios-build}"
  # The folder is emptied with `rm -rf`: never one that holds anything else.
  if [[ -z "${work}" || "${work%/}" == "" || "${work%/}" == "${HOME%/}" ]]; then
    echo "error: AMULE_IOS_WORK must be a folder of its own, not '${work}'" >&2
    exit 1
  fi
  rm -rf "${work}"
  mkdir -p "${work}/src"
  work="$(cd "${work}" && pwd)"

  local amule_archive wx_archive cryptopp_archive boost_archive
  amule_archive="$(source_archive amule)"
  wx_archive="$(source_archive wxwidgets)"
  cryptopp_archive="$(source_archive cryptopp)"
  boost_archive="$(source_archive boost)"
  amule_src="$(extract "${amule_archive}" "${work}/src/amule")"
  wx_src="$(extract "${wx_archive}" "${work}/src/wxwidgets")"
  cryptopp_src="$(extract "${cryptopp_archive}" "${work}/src/cryptopp")"
  boost_src="$(extract "${boost_archive}" "${work}/src/boost")"
  cryptopp_version="$(prop ios-src.cryptopp.version)"
  boost_version="$(prop ios-src.boost.version)"

  local patch_file
  for patch_file in "${patches}"/*.patch; do
    echo "iOS engine: applying ${patch_file##*/}" >&2
    patch -d "${amule_src}" -p1 -N -s -i "${patch_file}"
  done

  # The iOS SDK lacks netinet6/in6_var.h, which aMule's NetworkInterfaces.cpp
  # includes, and the three headers it includes: taken from the macOS SDK of
  # the same Xcode, never committed.
  local mac_sdk header
  mac_sdk="$(xcrun --sdk macosx --show-sdk-path)"
  for header in netinet6/in6_var.h sys/protosw.h sys/kern_event.h sys/sys_domain.h; do
    mkdir -p "${work}/compat/$(dirname "${header}")"
    cp "${mac_sdk}/usr/include/${header}" "${work}/compat/${header}"
  done

  # aMule's COMPILE_DATE is __DATE__: the source release's own date instead of
  # today's, so that two builds of the same sources are the same.
  SOURCE_DATE_EPOCH="$(stat -f %m "${amule_src}/CMakeLists.txt")"
  export SOURCE_DATE_EPOCH
  export ZERO_AR_DATE=1

  build_platform device
  build_platform simulator
  check_objc_classes device
  check_objc_classes simulator

  local name
  mkdir -p "${work}/xcframeworks"
  for name in AmuleDaemon AmuleApi; do
    rm -rf "${work}/xcframeworks/${name}.xcframework"
    xcodebuild -create-xcframework \
      -framework "${work}/frameworks/device/${name}.framework" \
      -framework "${work}/frameworks/simulator/${name}.framework" \
      -output "${work}/xcframeworks/${name}.xcframework" >/dev/null
    # xcodebuild lists the two slices in either order from one run to the
    # next (seen on two builds of identical binaries): sorted, the zip's
    # bytes depend on the frameworks alone.
    python3 -I -c '
import plistlib, sys
path = sys.argv[1]
with open(path, "rb") as f:
    info = plistlib.load(f)
info["AvailableLibraries"].sort(key=lambda library: library["LibraryIdentifier"])
with open(path, "wb") as f:
    plistlib.dump(info, f, sort_keys=True)
' "${work}/xcframeworks/${name}.xcframework/Info.plist"
    deterministic_zip "${work}/xcframeworks" "${name}.xcframework" "${out}/${name}.xcframework.zip"
  done

  source_archive_for "${out}" "${amule_archive}" "${wx_archive}" "${cryptopp_archive}" "${boost_archive}"

  (cd "${out}" && shasum -a 256 AmuleDaemon.xcframework.zip AmuleApi.xcframework.zip "$(prop ios-source.file)" > SHA256SUMS)
  cat "${out}/SHA256SUMS"
  if check "${out}"; then
    echo "iOS engine: the zips equal the hashes in ${props##*/}"
  else
    echo "iOS engine: the zips differ from the hashes in ${props##*/}: if this build is the new artefact, put its hashes there"
  fi
}

# The corresponding source of the two frameworks: what this build read, as it
# read it. The upstream archives unchanged, the patches, this script and the
# properties that pin everything.
source_archive_for() {
  local out="$1"
  shift
  local name
  name="$(prop ios-source.file)"
  local stage="${work}/source/${name%.tar.gz}"
  rm -rf "${work}/source"
  mkdir -p "${stage}/upstream" "${stage}/tool/ios_patches"
  cp "$@" "${stage}/upstream/"
  # The cache's archives are mode 600 (mktemp): the archive's readers get 644.
  chmod 644 "${stage}"/upstream/*
  cp "${patches}"/*.patch "${stage}/tool/ios_patches/"
  cp "${tool}/engine_ios.sh" "${stage}/tool/"
  cp "${props}" "${stage}/"
  cat > "${stage}/README.txt" <<README
aMule ${version} for iOS, revision ${revision}: the source of AmuleDaemon.xcframework
and AmuleApi.xcframework, published next to them.

upstream/            the archives the build reads, unchanged: aMule's source release
                     (GPL-2.0-or-later), wxWidgets (wxWindows Library Licence),
                     Crypto++ (Boost Software License) and the Boost headers (BSL-1.0)
tool/ios_patches/    the changes made to aMule's source, applied in order
tool/engine_ios.sh   the build script
amule_release.properties
                     where each archive comes from, and its SHA-256

To rebuild: put amule_release.properties next to tool/, the archives in
<cache>/${version}/ios-src/ (see engine_ios.sh) or let it download them, and run
tool/engine_ios.sh build <output folder> on a Mac with Xcode, cmake and ninja.
Four headers of the macOS SDK (netinet6/in6_var.h, sys/protosw.h,
sys/kern_event.h, sys/sys_domain.h) are copied from Xcode by the script.
README
  find "${work}/source" -exec touch -h -t 200001010000 {} +
  (cd "${work}/source" && find "${name%.tar.gz}" | LC_ALL=C sort > "${work}/source.list" \
    && tar -c -n --no-xattrs --no-mac-metadata -T "${work}/source.list" --uid 0 --gid 0 --uname "" --gname "" | gzip -n -9 > "${out}/${name}")
}

check() {
  local out="${1:?missing the output folder}" ok=0
  local key file
  for key in ios-daemon ios-api; do
    file="${out}/$(prop "${key}.file")"
    if [[ ! -f "${file}" ]]; then
      echo "${file##*/}: missing" >&2
      ok=1
    elif [[ "$(sha256_of "${file}")" != "$(prop "${key}.sha256")" ]]; then
      echo "${file##*/}: $(sha256_of "${file}"), pinned $(prop "${key}.sha256")" >&2
      ok=1
    fi
  done
  return "${ok}"
}

install_local() {
  local out="${1:?missing the output folder}"
  local dest="${2:-${plugin}/ios/amule_engine}/LocalEngine"
  rm -rf "${dest}"
  mkdir -p "${dest}"
  local key
  for key in ios-daemon ios-api; do
    unzip -q "${out}/$(prop "${key}.file")" -d "${dest}"
  done
  echo "${dest}"
}

case "${1:-}" in
  build) build "${2:-}" ;;
  check) check "${2:-}" ;;
  install-local) install_local "${2:-}" "${3:-}" ;;
  *)
    echo "usage: $0 build <folder> | check <folder> | install-local <folder> [<Swift package folder>]" >&2
    exit 2
    ;;
esac
