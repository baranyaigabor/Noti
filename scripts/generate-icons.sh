#!/usr/bin/env bash
# Renders every app icon from assets/noti-icon.svg, the single source of the logo (SPEC 2.4/A):
#   iPhone   AppIcon 1024x1024, opaque RGB, corner #000000 (App Store rule). Full bleed.
#   Watch    AppIcon 1024x1024, opaque RGB, corner #000000. Full bleed. Single size for watchOS: a catalog with
#            only watch-marketing compiles, but notifications and the home screen show an empty icon.
#   Mac      AppIcon 16 to 1024 px (@1x and @2x), RGBA. The same logo on a rounded black tile inside the
#            standard macOS icon grid (824 of 1024 px, 100 px margin), so it sits level with other Mac apps.
#            Corners outside the tile are transparent, as macOS expects.
# Rerunnable: overwrites the PNG files and the Contents.json files of the three asset catalogs.
# Requires: rsvg-convert (brew install librsvg), sips, /usr/bin/python3 (macOS).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SVG="$ROOT/assets/noti-icon.svg"
IOS_CATALOG="$ROOT/apple/Targets/iOSApp/Assets.xcassets"
WATCH_CATALOG="$ROOT/apple/Targets/WatchApp/Assets.xcassets"
MAC_CATALOG="$ROOT/apple/Targets/MacApp/Assets.xcassets"
BG="#000000"

fail() {
  echo "generate-icons: error: $*" >&2
  exit 1
}

command -v rsvg-convert >/dev/null 2>&1 \
  || fail "rsvg-convert not found. Install it with: brew install librsvg"
command -v sips >/dev/null 2>&1 || fail "sips not found (this script needs macOS)"
[[ -x /usr/bin/python3 ]] || fail "/usr/bin/python3 not found (needed for the pixel checks)"
[[ -f "$SVG" ]] || fail "source SVG missing: $SVG"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/noti-icons.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# render <svg> <pixels> <out> <background colour or "none">
render() {
  local svg="$1" size="$2" out="$3" background="$4"
  if [[ "$background" == "none" ]]; then
    rsvg-convert -w "$size" -h "$size" -f png -o "$out" "$svg"
  else
    rsvg-convert -w "$size" -h "$size" -b "$background" -f png -o "$out" "$svg"
  fi || fail "rsvg-convert failed for $svg at ${size}px"
}

# verify <png> <pixels> <opaque|transparent>: size, format, alpha and the corner pixel. Runs before a file is published.
verify() {
  local file="$1" size="$2" kind="$3"
  local props width height alpha format
  props="$(sips -g pixelWidth -g pixelHeight -g hasAlpha -g format "$file")" \
    || fail "sips could not read $file"
  width="$(awk '/pixelWidth/{print $2}' <<<"$props")"
  height="$(awk '/pixelHeight/{print $2}' <<<"$props")"
  alpha="$(awk '/hasAlpha/{print $2}' <<<"$props")"
  format="$(awk '/format/{print $2}' <<<"$props")"

  [[ "$width" == "$size" && "$height" == "$size" ]] \
    || fail "$(basename "$file") is ${width}x${height}, expected ${size}x${size}"
  [[ "$format" == "png" ]] || fail "$(basename "$file"): wrong format $format"
  if [[ "$kind" == "opaque" ]]; then
    [[ "$alpha" == "no" ]] || fail "$(basename "$file") has an alpha channel (hasAlpha: $alpha)"
  else
    [[ "$alpha" == "yes" ]] || fail "$(basename "$file") has no alpha channel (hasAlpha: $alpha)"
  fi

  /usr/bin/python3 -I - "$file" "$kind" <<'PY' || fail "$(basename "$file"): pixel check failed"
import struct, sys, zlib
path, kind = sys.argv[1], sys.argv[2]
data = open(path, "rb").read()
assert data[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG file"
pos, idat, ihdr = 8, b"", None
while pos < len(data):
    (length,) = struct.unpack(">I", data[pos:pos + 4])
    tag = data[pos + 4:pos + 8]
    body = data[pos + 8:pos + 8 + length]
    if tag == b"IHDR":
        ihdr = body
    elif tag == b"IDAT":
        idat += body
    pos += 12 + length
width, height, depth, colour_type = struct.unpack(">IIBB", ihdr[:10])
bytes_per_pixel = {2: 3, 6: 4}.get(colour_type)
assert depth == 8 and bytes_per_pixel, f"expected 8-bit RGB or RGBA, got type {colour_type}, depth {depth}"
raw = zlib.decompress(idat)
# Every PNG filter predicts 0 for pixel (0, 0), so the bytes after the filter byte are the real colour.
corner = raw[1:1 + bytes_per_pixel]
if kind == "opaque":
    assert colour_type == 2 and corner == b"\x00\x00\x00", f"corner is {corner.hex()}, expected 000000 RGB"
else:
    assert colour_type == 6 and corner[3] == 0, f"corner alpha is {corner[3]}, expected 0"
PY
}

# Root Contents.json of an asset catalog.
write_catalog_root() {
  cat > "$1/Contents.json" <<'JSON'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON
}

mkdir -p "$IOS_CATALOG/AppIcon.appiconset" "$WATCH_CATALOG/AppIcon.appiconset" "$MAC_CATALOG/AppIcon.appiconset"

# MARK: iPhone

render "$SVG" 1024 "$WORK/AppIcon.png" "$BG"
verify "$WORK/AppIcon.png" 1024 opaque
mv "$WORK/AppIcon.png" "$IOS_CATALOG/AppIcon.appiconset/AppIcon.png"
write_catalog_root "$IOS_CATALOG"
cat > "$IOS_CATALOG/AppIcon.appiconset/Contents.json" <<'JSON'
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

# MARK: Apple Watch

render "$SVG" 1024 "$WORK/AppIcon-1024.png" "$BG"
verify "$WORK/AppIcon-1024.png" 1024 opaque
mv "$WORK/AppIcon-1024.png" "$WATCH_CATALOG/AppIcon.appiconset/AppIcon-1024.png"
write_catalog_root "$WATCH_CATALOG"
cat > "$WATCH_CATALOG/AppIcon.appiconset/Contents.json" <<'JSON'
{
  "images" : [
    {
      "filename" : "AppIcon-1024.png",
      "idiom" : "universal",
      "platform" : "watchos",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

# MARK: Mac

# The Mac variant reuses the logo path of the source SVG, scaled to 80% and centred on the grid tile.
PATH_DATA="$(sed -n 's/.*d="\([^"]*\)".*/\1/p' "$SVG" | head -n 1)"
[[ -n "$PATH_DATA" ]] || fail "no logo path found in $SVG"
MAC_SVG="$WORK/noti-icon-macos.svg"
cat > "$MAC_SVG" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <rect x="100" y="100" width="824" height="824" rx="185" fill="#000000" />
  <path fill="#FFFFFF" fill-rule="evenodd" transform="translate(512 512) scale(0.8) translate(-512 -512)" d="$PATH_DATA" />
</svg>
SVG

MAC_SIZES=(
  "16:icon_16x16.png"
  "32:icon_16x16@2x.png"
  "32:icon_32x32.png"
  "64:icon_32x32@2x.png"
  "128:icon_128x128.png"
  "256:icon_128x128@2x.png"
  "256:icon_256x256.png"
  "512:icon_256x256@2x.png"
  "512:icon_512x512.png"
  "1024:icon_512x512@2x.png"
)
for entry in "${MAC_SIZES[@]}"; do
  size="${entry%%:*}"
  name="${entry#*:}"
  render "$MAC_SVG" "$size" "$WORK/$name" none
  verify "$WORK/$name" "$size" transparent
  mv "$WORK/$name" "$MAC_CATALOG/AppIcon.appiconset/$name"
done
write_catalog_root "$MAC_CATALOG"
cat > "$MAC_CATALOG/AppIcon.appiconset/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "icon_16x16.png", "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16x16@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32x32.png", "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32x32@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128x128.png", "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128x128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256x256.png", "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256x256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512x512.png", "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512x512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

for json in \
  "$IOS_CATALOG/AppIcon.appiconset/Contents.json" \
  "$WATCH_CATALOG/AppIcon.appiconset/Contents.json" \
  "$MAC_CATALOG/AppIcon.appiconset/Contents.json"; do
  /usr/bin/python3 -I -m json.tool "$json" >/dev/null || fail "invalid JSON: $json"
done

echo "generate-icons: wrote iPhone (1024 opaque), Watch (1024 opaque) and Mac (${#MAC_SIZES[@]} PNG, RGBA) AppIcon sets"
