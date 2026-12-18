#!/usr/bin/env bash
#
# The engine's desktop binaries (amuled, amuleapi and what they load), taken
# from the aMule release written in ../amule_release.properties, verified by
# SHA-256 and kept in a per-user cache. The plugin does not carry them: ~100 MB
# on macOS, and they are not ours to redistribute. Android does not come
# through here: the plugin's Gradle build (android/build.gradle.kts) downloads
# and patches them.
#
#   engine_binaries.sh fetch <macos|linux-x64|linux-arm64|windows-x64>
#       downloads (if missing) and extracts; prints the folder holding bin/,
#       licenses/ (and on macOS libs/). For a platform's packaging step, or by
#       hand.
#   engine_binaries.sh bundle-macos
#       from the app's Xcode build phase, after Flutter has assembled the app
#       and before signing: copies bin/amuled, bin/amuleapi and libs/ into
#       Contents/Resources, and licenses/ as Contents/Resources/amule-licenses.
#       Reads Xcode's TARGET_BUILD_DIR and CONTENTS_FOLDER_PATH.
#   engine_binaries.sh bundle-windows <executable folder>
#       from the Windows app's CMake install step (with Git for Windows' bash):
#       copies amuled.exe, amuleapi.exe, the DLLs and ca-bundle.crt into
#       <folder>/bin, where the app looks for them, and licenses/ into
#       <folder>/bin/licenses.
#
# The cache is in $AMULE_ENGINE_CACHE if set, otherwise
# ~/Library/Caches/amule_engine on macOS and ${XDG_CACHE_HOME:-~/.cache}/amule_engine
# elsewhere, one folder per version. With the archive in the cache there is no
# network access. The archive is verified against the hash pinned in
# amule_release.properties; the extraction is not: it carries a .sha256 (the
# pinned hash of the archive it comes from and that of every extracted file)
# written by us next to the files, and at every use it is checked for
# corruption — a file truncated or changed by mistake. It is no proof against
# someone replacing it: whoever can write the files can rewrite the .sha256
# too. One that no longer matches is redone from the archive, itself verified
# again.
set -euo pipefail

props="$(cd "$(dirname "$0")/.." && pwd)/amule_release.properties"

prop() {
  local value
  value="$(sed -n "s/^$1=//p" "${props}")"
  if [[ -z "${value}" ]]; then
    echo "error: $1 missing in ${props}" >&2
    exit 1
  fi
  local version
  version="$(sed -n 's/^version=//p' "${props}")"
  echo "${value//\{version\}/${version}}"
}

if [[ -n "${AMULE_ENGINE_CACHE:-}" ]]; then
  cache_root="${AMULE_ENGINE_CACHE}"
elif [[ "$(uname -s)" == Darwin ]]; then
  cache_root="${HOME}/Library/Caches/amule_engine"
else
  cache_root="${XDG_CACHE_HOME:-${HOME}/.cache}/amule_engine"
fi
cache="${cache_root}/$(prop version)"

# shasum comes with perl, which a minimal Linux may lack; sha256sum with
# coreutils, which macOS does not guarantee. Same output format, «<hash>  <file>».
# An array and not a function: xargs, below, runs a command, and a function
# called sha256 from xargs finds macOS's /sbin/sha256, which writes another format.
if command -v shasum >/dev/null 2>&1; then
  sha256=(shasum -a 256)
else
  sha256=(sha256sum)
fi

sha256_of() {
  "${sha256[@]}" "$1" | cut -d' ' -f1
}

# The expected content of an extraction's .sha256: the hash of the archive it
# comes from (a release republished under the same version number invalidates
# it) and that of every file under bin/, libs/ and licenses/. Entries starting with a dot
# stay out: they are the .sha256 itself and the folder of a concurrent
# extraction that lost the race.
manifest() {
  local dir="$1" archive_sha="$2"
  echo "archive ${archive_sha}"
  (cd "${dir}" && find . -type f ! -path './.*' -print0 | LC_ALL=C sort -z | xargs -0 "${sha256[@]}")
}

# A platform's archive, from the cache or from the network. It is written into
# a uniquely named temporary file (two parallel builds do not collide) and moved
# only once verified: an interrupted download does not end up in the cache.
archive() {
  local platform="$1"
  local file sha url
  file="$(prop "${platform}.file")"
  sha="$(prop "${platform}.sha256")"
  url="$(prop url)"
  url="${url//\{file\}/${file}}"
  mkdir -p "${cache}"
  if [[ -f "${cache}/${file}" ]]; then
    if [[ "$(sha256_of "${cache}/${file}")" == "${sha}" ]]; then
      echo "${cache}/${file}"
      return
    fi
    echo "aMule: ${cache}/${file} does not match its hash, downloading it again" >&2
  fi
  echo "aMule: downloading ${url}" >&2
  # Global, not local: the trap reads it even when set -e exits halfway.
  part="$(mktemp "${cache}/.${file}.XXXXXX")"
  trap 'rm -f "${part}"' EXIT
  curl -fsSL --retry 2 -o "${part}" "${url}" >&2
  local actual
  actual="$(sha256_of "${part}")"
  if [[ "${actual}" != "${sha}" ]]; then
    echo "error: SHA-256 of ${file} is ${actual}, expected ${sha}" >&2
    exit 1
  fi
  # Same filesystem: atomic rename. If a concurrent build has just put the same
  # archive there, verified too, it is replaced with an identical one.
  mv -f "${part}" "${cache}/${file}"
  trap - EXIT
  echo "${cache}/${file}"
}

# Extracts into a temporary folder and moves it into place only when complete
# and with its .sha256; at every use it checks it for corruption (against that
# .sha256, not against a pinned hash), and one that does not match is redone.
fetch() {
  local platform="$1"
  local dest="${cache}/${platform}"
  local sha
  sha="$(prop "${platform}.sha256")"
  if [[ -d "${dest}" ]]; then
    # Without licenses/ it is an extraction made before they were copied:
    # complete for its own .sha256, but not for the bundle steps.
    if [[ -d "${dest}/licenses" && -f "${dest}/.sha256" && "$(cat "${dest}/.sha256")" == "$(manifest "${dest}" "${sha}")" ]]; then
      echo "${dest}"
      return
    fi
    if [[ ! -d "${dest}/licenses" ]]; then
      echo "aMule: ${dest} has no licenses/, redoing it from the archive" >&2
    else
      echo "aMule: ${dest} does not match its .sha256, redoing it from the archive" >&2
    fi
    rm -rf "${dest}"
  fi
  local src
  src="$(archive "${platform}")"
  # Globals, not local: the trap reads them even when set -e exits halfway. out
  # has a unique name for the race of the final `mv`, below.
  tmp="$(mktemp -d "${cache}/.${platform}.XXXXXX")"
  out="$(mktemp -d "${cache}/.${platform}.out.XXXXXX")"
  # The DMG is detached even if a step after the mount fails: without this, a
  # failed `cp` leaves the volume mounted.
  mount=""
  trap 'if [[ -n "${mount}" ]]; then hdiutil detach "${mount}" >/dev/null 2>&1 || true; fi; rm -rf "${tmp}" "${out}"' EXIT
  mkdir -p "${out}/bin" "${out}/licenses"
  # Next to the binaries, their licences: aMule's (LICENSE.md, THIRDPARTY.md)
  # and those of the libraries each archive bundles (its licenses/, one folder
  # per library), which must travel with the binaries (THIRDPARTY.md).
  case "${platform}" in
    macos)
      mount="${tmp}/mount"
      mkdir -p "${mount}"
      hdiutil attach "${src}" -nobrowse -readonly -mountpoint "${mount}" >/dev/null
      cp "${mount}/aMule.app/Contents/MacOS/amuled" "${mount}/aMule.app/Contents/MacOS/amuleapi" "${out}/bin/"
      # amuled and amuleapi load their dylibs from @executable_path/../libs/: on
      # their own they die at launch with «Library not loaded». The whole folder
      # is copied: the dylibs also reference each other.
      cp -R "${mount}/aMule.app/Contents/libs" "${out}/libs"
      local mac_res="${mount}/aMule.app/Contents/Resources"
      cp "${mac_res}/LICENSE.md" "${mac_res}/THIRDPARTY.md" "${out}/licenses/"
      cp -R "${mac_res}/licenses/." "${out}/licenses/"
      hdiutil detach "${mount}" >/dev/null
      mount=""
      ;;
    linux-x64 | linux-arm64)
      tar -xzf "${src}" -C "${tmp}"
      # Statically linked: nothing else is needed. amuleapi-static/ is the web
      # interface for the browser, which the app does not use.
      local inner="${tmp}/$(basename "${src}" .tar.gz)"
      cp "${inner}/amuled" "${inner}/amuleapi" "${out}/bin/"
      cp "${inner}/LICENSE.md" "${inner}/THIRDPARTY.md" "${out}/licenses/"
      cp -R "${inner}/licenses/." "${out}/licenses/"
      ;;
    windows-x64)
      unzip -q "${src}" -d "${tmp}/win"
      # The executables are in amule-portable-x64/bin/ with the DLLs they load
      # (wx, cryptopp, upnp, curl...) and curl's ca-bundle.crt: Windows looks for
      # DLLs next to the .exe, so they all go into bin/.
      local win="${tmp}/win/amule-portable-x64/bin"
      cp "${win}/amuled.exe" "${win}/amuleapi.exe" "${win}"/*.dll "${win}/ca-bundle.crt" "${out}/bin/"
      local win_doc="${tmp}/win/amule-portable-x64/share/doc/amule"
      cp "${win_doc}/LICENSE.md" "${win_doc}/THIRDPARTY.md" "${out}/licenses/"
      cp -R "${tmp}/win/amule-portable-x64/licenses/." "${out}/licenses/"
      ;;
  esac
  chmod 755 "${out}/bin/"*
  manifest "${out}" "${sha}" > "${out}/.sha256"
  # `mv` onto a folder that already exists does not fail: it lands inside it. If
  # a concurrent build put its extraction there before us, ours arrived in
  # ${dest}/.<name>, which the manifest ignores, and is thrown away: the first
  # one wins.
  mv "${out}" "${dest}"
  rm -rf "${dest}/$(basename "${out}")" "${tmp}"
  trap - EXIT
  echo "${dest}"
}

bundle_macos() {
  local root
  root="$(fetch macos)"
  local resources="${TARGET_BUILD_DIR:?}/${CONTENTS_FOLDER_PATH:?}/Resources"

  # An app built without the engine starts and downloads nothing, without
  # saying why: better to stop the build.
  for binary in amuled amuleapi; do
    if [[ ! -x "${root}/bin/${binary}" ]]; then
      echo "error: ${root}/bin/${binary} missing: delete ${root} and rebuild" >&2
      exit 1
    fi
  done
  # An empty libs/ too is an engine that dies at launch with «Library not loaded».
  if ! compgen -G "${root}/libs/*.dylib" > /dev/null; then
    echo "error: no .dylib in ${root}/libs: delete ${root} and rebuild" >&2
    exit 1
  fi

  mkdir -p "${resources}/bin"
  # Copy into a temporary file and then `mv`: a `cp` over the file rewrites the
  # same inode, and an amuled running from there (one that survived an app crash
  # and was adopted by DesktopDaemonService at restart) can be killed by the
  # kernel for a code signature no longer valid. `mv` replaces the entry, and
  # the old inode stays with the process using it.
  for binary in amuled amuleapi; do
    cp -p "${root}/bin/${binary}" "${resources}/bin/.${binary}.tmp"
    mv -f "${resources}/bin/.${binary}.tmp" "${resources}/bin/${binary}"
  done
  # --delete: a dylib removed by a new release does not stay in the bundle.
  rsync -a --delete "${root}/libs/" "${resources}/libs/"
  rsync -a --delete "${root}/licenses/" "${resources}/amule-licenses/"
}

# Everything in bin/ and not next to the app's executable: Windows loads
# amuled's DLLs from its folder, and the same libraries (zlib1.dll, libcurl...)
# next to the app could be a plugin's, of another version.
bundle_windows() {
  local dest="${1:?missing the destination folder}/bin"
  local root
  root="$(fetch windows-x64)"

  for binary in amuled.exe amuleapi.exe; do
    if [[ ! -f "${root}/bin/${binary}" ]]; then
      echo "error: ${root}/bin/${binary} missing: delete ${root} and rebuild" >&2
      exit 1
    fi
  done
  if ! compgen -G "${root}/bin/*.dll" > /dev/null; then
    echo "error: no .dll in ${root}/bin: delete ${root} and rebuild" >&2
    exit 1
  fi

  mkdir -p "${dest}"
  # Only the changed files: Windows does not let a running .exe be overwritten,
  # and an amuled adopted at the app's restart runs from right here. If equal,
  # it is left alone and the build goes on.
  local file
  for file in "${root}/bin/"*; do
    if ! cmp -s "${file}" "${dest}/${file##*/}" && ! cp -p "${file}" "${dest}/"; then
      echo "error: cannot replace ${dest}/${file##*/}: is it in use? Close the app (or stop amuled and amuleapi) and rebuild" >&2
      exit 1
    fi
  done
  # Like `rsync --delete` on macOS: a DLL removed by a new release does not stay.
  # Regular files only: a folder someone put here is left alone (`rm -f` on it
  # fails, and under `set -e` that failed the build).
  for file in "${dest}/"*; do
    if [[ -f "${file}" && ! -e "${root}/bin/${file##*/}" ]]; then
      rm -f "${file}"
    fi
  done
  # Text files, never in use: replaced whole.
  rm -rf "${dest}/licenses"
  cp -R "${root}/licenses" "${dest}/licenses"
}

case "${1:-}" in
  fetch)
    case "${2:-}" in
      macos | linux-x64 | linux-arm64 | windows-x64) fetch "$2" ;;
      *)
        echo "error: platform: macos, linux-x64, linux-arm64, windows-x64" >&2
        exit 2
        ;;
    esac
    ;;
  bundle-macos)
    bundle_macos
    ;;
  bundle-windows)
    bundle_windows "${2:-}"
    ;;
  *)
    echo "usage: $0 fetch <macos|linux-x64|linux-arm64|windows-x64> | bundle-macos | bundle-windows <folder>" >&2
    exit 2
    ;;
esac
