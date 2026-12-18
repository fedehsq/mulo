#!/usr/bin/env bash
#
# Rasterises the Mulo brand mark into the app's icons.
#
#   tool/brand_icons.sh
#
# Input, in `tool/brand/` (the vector, redrawn from the reference in
# `docs/design/brand/icon_reference.png`):
#   mulo_mark.svg        the mark alone, on a transparent background
#   mulo_tile.svg        the mark on its tile: the whole icon
#   mulo_foreground.svg  the mark on the adaptive icon's 108dp canvas
#   mulo_monochrome.svg  its one-colour silhouette, for themed icons
#   mulo_status.svg      the cropped silhouette, for the macOS menu bar
#   mulo_tv_icon.svg     the TV's icon, and iOS's: the mark on a full-canvas
#                        background
#   mulo_tv_banner.svg   the TV's banner: the mark and the name «Mulo. TV»
#
# Output — all generated, never edited by hand, regenerated:
#   apps/mulo/android/app/src/main/res/mipmap-*/ic_launcher_foreground.png
#   apps/mulo/android/app/src/main/res/mipmap-*/ic_launcher_monochrome.png
#   apps/mulo/android/app/src/main/res/mipmap-*/ic_launcher.png   (legacy icon)
#   apps/mulo/assets/images/mulo_logo.png                         (the header logo)
#   apps/mulo/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png (macOS icon)
#   apps/mulo/macos/Runner/Assets.xcassets/StatusBarIcon.imageset/status_icon_*.png
#                                                       (macOS menu bar)
#   apps/mulo/windows/runner/resources/app_icon.ico               (Windows icon)
#   apps/mulo/ios/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png
#                                                       (iOS icon)
#   apps/tv/android/app/src/main/res/mipmap-*/ic_launcher.png     (the TV's icon)
#   apps/tv/android/app/src/main/res/drawable-xhdpi/tv_banner.png (the TV's banner)
#
# The adaptive icon's background does not go through here: it is an Android
# vector (`res/drawable/ic_launcher_background.xml`) with the colours of
# `res/values/brand_colors.xml`, a hand-kept copy of `mulo_tile.svg`'s; other
# hand-kept copies are the gradients of `mulo_tv_icon.svg` and
# `mulo_tv_banner.svg`.
#
# Why write the mipmaps directly instead of going through
# flutter_launcher_icons: that tool reads only PNGs, so it would have wanted
# intermediate source PNGs kept out of the bundle, and it applies an inset of
# its own to the foreground that would have to be zeroed by hand (CLAUDE.md,
# Theme). Here the sizes are written in the two vectors, and the PNGs come out
# at their final size: no intermediates, no one else's inset.
#
# Prerequisite: `rsvg-convert` (librsvg), on the Mac `brew install librsvg`;
# for the Windows icon also `python3`, which on the Mac comes with Xcode's
# tools; for the TV banner `fc-match` (fontconfig, comes with librsvg).
# It also renders the mark's glow (feGaussianBlur) and the <image> elements
# that pull mulo_mark.svg into the other two vectors.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v rsvg-convert >/dev/null 2>&1; then
  echo "rsvg-convert not found: brew install librsvg" >&2
  exit 1
fi

res=apps/mulo/android/app/src/main/res

# The monochrome layer wants the mark without the glow: mulo_monochrome.svg is
# rendered next to a copy of mulo_mark.svg whose filter the sed removes.
# The check before the sed is there so that a renamed filter does not silently
# let through a themed icon with the halo.
if ! grep -q 'filter="url(#glow)"' tool/brand/mulo_mark.svg; then
  echo "mulo_mark.svg: filter=\"url(#glow)\" not found, update the script" >&2
  exit 1
fi
flat=$(mktemp -d)
trap 'rm -rf "$flat"' EXIT
sed 's/ filter="url(#glow)"//' tool/brand/mulo_mark.svg > "$flat/mulo_mark.svg"
cp tool/brand/mulo_monochrome.svg tool/brand/mulo_status.svg "$flat/"

# The TV banner has text, and rsvg-convert lays it out with Pango: on the Mac
# Pango goes to CoreText, which does not have Plus Jakarta Sans and silently
# falls back to Helvetica. Hence fontconfig (PANGOCAIRO_BACKEND=fc) with a
# configuration that knows only apps/shared/assets/fonts: the result does not
# depend on the fonts installed on the machine running the script. fontconfig
# is asked whether the family resolves here, before writing any PNG, so that a
# moved folder gives neither a banner with the name in another typeface nor a
# script stopped halfway with the icons already rewritten.
if ! command -v fc-match >/dev/null 2>&1; then
  echo "fc-match not found: brew install fontconfig" >&2
  exit 1
fi
# The paths go inside an XML file: an & or a < in a folder name would break
# it.
xml_escape() {
  local s=$1
  # Quoted replacements: since bash 5.2 a bare & stands for the matched text.
  s=${s//&/"&amp;"}
  s=${s//</"&lt;"}
  s=${s//>/"&gt;"}
  s=${s//\"/"&quot;"}
  s=${s//\'/"&apos;"}
  printf '%s' "$s"
}
mkdir -p "$flat/fontcache"
cat > "$flat/fonts.conf" <<EOF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <dir>$(xml_escape "$PWD/apps/shared/assets/fonts")</dir>
  <cachedir>$(xml_escape "$flat/fontcache")</cachedir>
</fontconfig>
EOF
family=$(FONTCONFIG_FILE="$flat/fonts.conf" \
  fc-match -f '%{family[0]}|%{style[0]}' 'Plus Jakarta Sans:weight=bold')
if [[ "$family" != "Plus Jakarta Sans|Bold" ]]; then
  echo "Plus Jakarta Sans Bold not resolved by fontconfig ($family)" >&2
  exit 1
fi

# Android density and dp factor: 48dp the legacy icon, 108dp the adaptive
# foreground's canvas (and the monochrome layer's, which has the same canvas).
for pair in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  density=${pair%%:*}
  scale=${pair##*:}
  legacy=$(awk "BEGIN { print 48 * $scale }")
  foreground=$(awk "BEGIN { print 108 * $scale }")
  mkdir -p "$res/mipmap-$density"
  rsvg-convert -w "$legacy" -h "$legacy" tool/brand/mulo_tile.svg \
    -o "$res/mipmap-$density/ic_launcher.png"
  rsvg-convert -w "$foreground" -h "$foreground" tool/brand/mulo_foreground.svg \
    -o "$res/mipmap-$density/ic_launcher_foreground.png"
  rsvg-convert -w "$foreground" -h "$foreground" "$flat/mulo_monochrome.svg" \
    -o "$res/mipmap-$density/ic_launcher_monochrome.png"
done

# 512px: the header draws it at 32dp, and 512 covers even a 4x with room to spare.
rsvg-convert -w 512 -h 512 tool/brand/mulo_tile.svg -o apps/mulo/assets/images/mulo_logo.png

# macOS: the runner's AppIcon, if there is one. On Apple's grid the tile takes
# 824 points of 1024, centred: full-canvas, the icon comes out larger than all
# those next to it in the Dock. No system mask crops it: the rounded corners
# are mulo_tile.svg's.
appicon=apps/mulo/macos/Runner/Assets.xcassets/AppIcon.appiconset
if [[ -d "$appicon" ]]; then
  for size in 16 32 64 128 256 512 1024; do
    tile=$(awk "BEGIN { print $size * 824 / 1024 }")
    inset=$(awk "BEGIN { print ($size - $tile) / 2 }")
    rsvg-convert -w "$tile" -h "$tile" \
      --page-width "$size" --page-height "$size" --left "$inset" --top "$inset" \
      tool/brand/mulo_tile.svg -o "$appicon/app_icon_$size.png"
  done
fi

# macOS: the menu bar icon, 18 points high (the size of the system icons up
# there), at 1x and 2x. It is a template image: the Contents.json beside it
# tells the system, which tints it for the theme.
statusicon=apps/mulo/macos/Runner/Assets.xcassets/StatusBarIcon.imageset
if [[ -d "$statusicon" ]]; then
  rsvg-convert -h 18 "$flat/mulo_status.svg" -o "$statusicon/status_icon_18.png"
  rsvg-convert -h 36 "$flat/mulo_status.svg" -o "$statusicon/status_icon_36.png"
fi

# Windows: the icon of the executable and of the window, an .ico holding one
# PNG per size. On Windows no grid shrinks the tile: it takes the whole canvas,
# like the icons next to it in the taskbar. python3 packs the .ico because no
# tool on the Mac writes one, and the format with PNG entries (since Windows
# Vista) is an index followed by the PNGs.
winicon=apps/mulo/windows/runner/resources/app_icon.ico
if [[ -d "${winicon%/*}" ]]; then
  sizes=(16 24 32 48 64 128 256)
  for size in "${sizes[@]}"; do
    rsvg-convert -w "$size" -h "$size" tool/brand/mulo_tile.svg \
      -o "$flat/win_$size.png"
  done
  python3 -I - "$winicon" "${sizes[@]/#/$flat/win_}" <<'PY'
import struct, sys
out, *paths = sys.argv[1:]
pngs = [open(p + '.png', 'rb').read() for p in paths]
offset = 6 + 16 * len(pngs)
index, data = struct.pack('<HHH', 0, 1, len(pngs)), b''
for png in pngs:
    # Width and height from the PNG's IHDR chunk; 256 is written as 0.
    w, h = struct.unpack('>II', png[16:24])
    index += struct.pack('<BBBBHHII', w % 256, h % 256, 0, 0, 1, 32,
                         len(png), offset + len(data))
    data += png
open(out, 'wb').write(index + data)
PY
fi

# iOS: one 1024 px image, from which Xcode makes every size, and on which
# iOS draws its own rounded mask. So the full-canvas icon and not the tile:
# the tile's transparent corners would come out black inside the mask, and its
# rounded ones would sit inside iOS's. The Contents.json beside it names this
# file alone.
iosicon=apps/mulo/ios/Runner/Assets.xcassets/AppIcon.appiconset
if [[ -d "$iosicon" ]]; then
  rsvg-convert -w 1024 -h 1024 tool/brand/mulo_tv_icon.svg \
    -o "$iosicon/app_icon_1024.png"
fi

# The TV: the legacy icon (no TV launcher uses the adaptive one) and the
# 320x180 banner the Android TV launcher shows (Amazon's Appstore uses the
# images of its listing). The icon is mulo_tv_icon.svg, full-canvas, not the
# tile: Fire TV shows a sideloaded app with its icon scaled up on a grey card,
# and the transparent corners made it look small. From mdpi to xxxhdpi
# (192 px): Fire TV takes the 192 or the 96 one. The banner xhdpi only: it is
# the density Android TV and Fire TV ask a banner in, and the launchers draw it
# smaller, not larger.
# The text's fontconfig is prepared and checked at the top of the script.
tvres=apps/tv/android/app/src/main/res
if [[ -d "$tvres" ]]; then
  for pair in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
    density=${pair%%:*}
    legacy=$(awk "BEGIN { print 48 * ${pair##*:} }")
    mkdir -p "$tvres/mipmap-$density"
    rsvg-convert -w "$legacy" -h "$legacy" tool/brand/mulo_tv_icon.svg \
      -o "$tvres/mipmap-$density/ic_launcher.png"
  done
  mkdir -p "$tvres/drawable-xhdpi"
  FONTCONFIG_FILE="$flat/fonts.conf" PANGOCAIRO_BACKEND=fc \
    rsvg-convert -w 320 -h 180 tool/brand/mulo_tv_banner.svg \
    -o "$tvres/drawable-xhdpi/tv_banner.png"
fi

echo "icons regenerated from tool/brand/"
