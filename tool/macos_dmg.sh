#!/usr/bin/env bash
#
# The macOS app's DMG, from a release build of apps/mulo.
#
#   tool/macos_dmg.sh [version]
#
# The version is that of apps/mulo/pubspec.yaml (without the +build) if none is
# passed; the GitHub release (.github/workflows/release.yml) passes the tag's.
# The DMG comes out in apps/mulo/build/dmg/Mulo-<version>.dmg: inside,
# Mulo.app, a link to /Applications, to drag it onto, and Licenses/.
#
# Ad hoc signature, and nothing else: no Developer ID and no notarization (the
# owner's decision). Whoever downloads it opens the app once from System
# Settings › Privacy & Security › «Open Anyway».
set -euo pipefail
cd "$(dirname "$0")/.."

# The `flutter` of the version pinned in `.fvmrc`, when fvm is there, like the
# other scripts in tool/.
if [[ -f .fvmrc ]] && command -v fvm >/dev/null 2>&1; then
  flutter_cmd=(fvm flutter)
else
  flutter_cmd=(flutter)
fi

version="${1:-$(sed -n 's/^version: *\([^+]*\).*/\1/p' apps/mulo/pubspec.yaml)}"
if [[ -z "${version}" ]]; then
  echo "error: no version in apps/mulo/pubspec.yaml" >&2
  exit 1
fi

(cd apps/mulo && "${flutter_cmd[@]}" build macos --release)

app=apps/mulo/build/macos/Build/Products/Release/Mulo.app

# An app without the engine, or with the engine without its dylibs, starts and
# downloads nothing (the same check as ci.yml's macos-build job).
res="${app}/Contents/Resources"
for bin in amuled amuleapi; do
  if [[ ! -x "${res}/bin/${bin}" ]]; then
    echo "error: ${res}/bin/${bin} missing or not executable" >&2
    exit 1
  fi
done
if ! compgen -G "${res}/libs/*.dylib" >/dev/null; then
  echo "error: no .dylib in ${res}/libs" >&2
  exit 1
fi

# Ad hoc again, the whole bundle. The build already signs it ad hoc, but not on
# a Mac with Signing.local.xcconfig (CLAUDE.md, Platforms), where the signature
# is Apple Development: a DMG made there would differ from CI's.
# --deep re-signs the frameworks in Contents/Frameworks; amuled, amuleapi and
# their dylibs sit in Resources, which codesign treats as resources and seals
# with their hash: they arrive already signed ad hoc from the aMule archive,
# and that signature is enough to run them on Apple Silicon (verified below).
# The entitlements must be passed again: --force would drop them.
codesign --force --deep --sign - \
  --entitlements apps/mulo/macos/Runner/Release.entitlements "${app}"
codesign --verify --deep --strict "${app}"
for f in "${res}"/bin/* "${res}"/libs/*.dylib; do
  codesign --verify --strict "${f}"
done

out_dir=apps/mulo/build/dmg
dmg="${out_dir}/Mulo-${version}.dmg"
stage="$(mktemp -d)"
trap 'rm -rf "${stage}"' EXIT
# ditto and not cp: it keeps the frameworks' symbolic links, extended
# attributes and signatures as they are.
ditto "${app}" "${stage}/Mulo.app"
ln -s /Applications "${stage}/Applications"
# The licences, next to the app: the app's LICENSE and NOTICE, the texts of
# what it ships (apps/shared/assets/licenses, its README says what is there),
# and aMule's and its libraries', which the engine's bundling put inside the
# app (Contents/Resources/amule-licenses).
if [[ ! -f "${res}/amule-licenses/LICENSE.md" ]]; then
  echo "error: ${res}/amule-licenses/LICENSE.md missing" >&2
  exit 1
fi
mkdir "${stage}/Licenses"
cp LICENSE NOTICE "${stage}/Licenses/"
cp -R apps/shared/assets/licenses/. "${stage}/Licenses/"
# The folder's README.md is for developers, not for whoever opens the DMG.
rm "${stage}/Licenses/README.md"
mkdir -p "${stage}/Licenses/amule/macos"
cp -R "${res}/amule-licenses/." "${stage}/Licenses/amule/macos/"

mkdir -p "${out_dir}"
rm -f "${dmg}"
# The volume is named with the product name, dot included; the file is not
# (Mulo-<version>.dmg), where «Mulo.-1.0.0» would read as a mistake.
# Up to three attempts: on GitHub's macOS runners hdiutil sometimes fails with
# «Resource busy» and passes on the next try (actions/runner-images#7522).
for attempt in 1 2 3; do
  if hdiutil create -volname "Mulo." -srcfolder "${stage}" \
    -fs HFS+ -format UDZO -ov "${dmg}"; then
    break
  fi
  if [[ "${attempt}" == 3 ]]; then
    echo "error: hdiutil create keeps failing" >&2
    exit 1
  fi
  sleep 5
done

echo "${dmg}"
