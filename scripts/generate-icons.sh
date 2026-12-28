#!/usr/bin/env bash
# Renders the 1024x1024 iOS AppIcon PNG from assets/noti-icon.svg and writes
# the asset catalog JSON. Rerunnable: overwrites the PNG and Contents.json.
#
# Output contract (App Store): opaque RGB PNG (no alpha channel), background #000000.
# Requires: rsvg-convert (brew install librsvg), sips, /usr/bin/python3 (macOS).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SVG="$ROOT/assets/noti-icon.svg"
CATALOG="$ROOT/apple/Targets/iOSApp/Assets.xcassets"
APPICON_DIR="$CATALOG/AppIcon.appiconset"
PNG_NAME="AppIcon.png"
SIZE=1024
BG="#000000"

fail() {
  echo "generate-icons: error: $*" >&2
  exit 1
}

command -v rsvg-convert >/dev/null 2>&1 \
  || fail "rsvg-convert not found. Install it with: brew install librsvg"
command -v sips >/dev/null 2>&1 || fail "sips not found (this script needs macOS)"
[[ -x /usr/bin/python3 ]] || fail "/usr/bin/python3 not found (needed for the pixel check)"
[[ -f "$SVG" ]] || fail "source SVG missing: $SVG"

mkdir -p "$APPICON_DIR"

TMP="$(mktemp "${TMPDIR:-/tmp}/noti-appicon.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

rsvg-convert -w "$SIZE" -h "$SIZE" -b "$BG" -f png -o "$TMP" "$SVG" \
  || fail "rsvg-convert failed for $SVG"

# Verify the rendered file before it replaces the old one.
props="$(sips -g pixelWidth -g pixelHeight -g hasAlpha -g format -g space "$TMP")" \
  || fail "sips could not read the rendered PNG"
width="$(awk '/pixelWidth/{print $2}' <<<"$props")"
height="$(awk '/pixelHeight/{print $2}' <<<"$props")"
alpha="$(awk '/hasAlpha/{print $2}' <<<"$props")"
format="$(awk '/format/{print $2}' <<<"$props")"
space="$(awk '/space/{print $2}' <<<"$props")"

[[ "$width" == "$SIZE" && "$height" == "$SIZE" ]] \
  || fail "wrong size ${width}x${height}, expected ${SIZE}x${SIZE}"
[[ "$alpha" == "no" ]] || fail "PNG has an alpha channel (hasAlpha: $alpha)"
[[ "$format" == "png" ]] || fail "wrong format: $format"
[[ "$space" == "RGB" ]] || fail "wrong colour space: $space"

/usr/bin/python3 -I - "$TMP" <<'PY' || fail "pixel check failed (corner must be exactly #000000, 8-bit RGB)"
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
assert data[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG file"
pos, idat, ihdr = 8, b"", None
while pos < len(data):
    (length,) = struct.unpack(">I", data[pos:pos + 4])
    kind = data[pos + 4:pos + 8]
    body = data[pos + 8:pos + 8 + length]
    if kind == b"IHDR":
        ihdr = body
    elif kind == b"IDAT":
        idat += body
    pos += 12 + length
width, height, depth, colour_type = struct.unpack(">IIBB", ihdr[:10])
assert colour_type == 2 and depth == 8, f"expected 8-bit RGB (type 2), got type {colour_type}, depth {depth}"
raw = zlib.decompress(idat)
# For pixel (0,0) every PNG filter predicts 0 (no left/up/diagonal neighbour),
# so the first three bytes after the filter byte are the real colour.
corner = raw[1:4]
assert corner == b"\x00\x00\x00", f"corner pixel is {corner.hex()}, expected 000000"
PY

mv "$TMP" "$APPICON_DIR/$PNG_NAME"
trap - EXIT

cat > "$CATALOG/Contents.json" <<'JSON'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

cat > "$APPICON_DIR/Contents.json" <<JSON
{
  "images" : [
    {
      "filename" : "$PNG_NAME",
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

/usr/bin/python3 -I -m json.tool "$APPICON_DIR/Contents.json" >/dev/null \
  || fail "generated Contents.json is not valid JSON"

echo "generate-icons: wrote $APPICON_DIR/$PNG_NAME (${width}x${height}, hasAlpha: $alpha, $space, corner #000000 OK)"
