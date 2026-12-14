#!/usr/bin/env bash
# Builds dist/RB2Midi.app (universal), signs it, and produces dist/RB2Midi.dmg and dist/RB2Midi.zip.
#
# Signing: ad-hoc by default. For a distributable build set both
#   DEVELOPER_ID_IDENTITY  a "Developer ID Application: ..." identity name
#   NOTARY_PROFILE         a notarytool keychain profile (xcrun notarytool store-credentials)
# The app is then signed with hardened runtime + timestamp, notarized, and stapled.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="$(cd "$SCRIPT_DIR/.." && pwd)"          # macos/
ROOT="$(cd "$PKG/.." && pwd)"                # repo root
DIST="$ROOT/dist"
APP="$DIST/RB2Midi.app"
RES_SRC="$PKG/Sources/RB2Midi/Resources"
VOLNAME="RB2Midi"

log() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# 1. Universal release build.
log "Building universal release binary"
swift build --package-path "$PKG" -c release --arch arm64 --arch x86_64 --product RB2Midi
BIN_DIR="$(swift build --package-path "$PKG" -c release --arch arm64 --arch x86_64 --show-bin-path)"
BIN="$BIN_DIR/RB2Midi"
[[ -f "$BIN" ]] || die "built binary not found at $BIN"
ARCHS="$(lipo -archs "$BIN")"
[[ " $ARCHS " == *" arm64 "* && " $ARCHS " == *" x86_64 "* ]] || die "binary is not universal (archs: $ARCHS)"
log "Architectures: $ARCHS"

# 2. Assemble the bundle.
log "Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/RB2Midi"
cp "$PKG/packaging/Info.plist" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Runtime images and the original license (read from the package resources).
cp "$RES_SRC"/*.png "$APP/Contents/Resources/"
cp "$ROOT/license.txt" "$APP/Contents/Resources/license.txt"

# Icon from the 128px original, scaled into an iconset.
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
ICONSET="$ICON_TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
SRC="$RES_SRC/aboutimage.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Verify every expected resource is in the bundle.
EXPECTED=(Contents/MacOS/RB2Midi Contents/Info.plist Contents/Resources/AppIcon.icns Contents/Resources/license.txt)
for f in "$RES_SRC"/*.png; do EXPECTED+=("Contents/Resources/$(basename "$f")"); done
for f in "${EXPECTED[@]}"; do
    [[ -s "$APP/$f" ]] || die "missing from bundle: $f"
done
log "Bundle contents verified (${#EXPECTED[@]} items)"

# 3. Signing.
if [[ -n "${DEVELOPER_ID_IDENTITY:-}" || -n "${NOTARY_PROFILE:-}" ]] \
   && ! [[ -n "${DEVELOPER_ID_IDENTITY:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
    log "WARNING: set both DEVELOPER_ID_IDENTITY and NOTARY_PROFILE for a notarized build; signing ad-hoc"
fi
if [[ -n "${DEVELOPER_ID_IDENTITY:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
    [[ "$DEVELOPER_ID_IDENTITY" == "Developer ID Application"* ]] \
        || die "DEVELOPER_ID_IDENTITY must be a \"Developer ID Application\" identity"
    NOTARIZE=1
    log "Signing with Developer ID (hardened runtime, timestamp)"
    codesign --force --deep --options runtime --timestamp --sign "$DEVELOPER_ID_IDENTITY" "$APP"
else
    NOTARIZE=0
    log "Signing ad-hoc (set DEVELOPER_ID_IDENTITY and NOTARY_PROFILE for a notarized build)"
    codesign --force --deep --options runtime --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

if [[ "$NOTARIZE" == 1 ]]; then
    log "Notarizing"
    NOTARY_ZIP="$ICON_TMP/notarize.zip"
    ditto -c -k --keepParent "$APP" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" --wait --keychain-profile "$NOTARY_PROFILE"
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    codesign --verify --deep --strict --verbose=2 "$APP"
fi

# 4. Packaging.
log "Creating DMG and ZIP"
rm -f "$DIST/RB2Midi.dmg" "$DIST/RB2Midi.zip"
STAGE="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP" "$STAGE"' EXIT
cp -R "$APP" "$STAGE/RB2Midi.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -ov -format UDZO "$DIST/RB2Midi.dmg" >/dev/null
if [[ "$NOTARIZE" == 1 ]]; then
    log "Signing and notarizing the DMG"
    codesign --sign "$DEVELOPER_ID_IDENTITY" --timestamp "$DIST/RB2Midi.dmg"
    xcrun notarytool submit "$DIST/RB2Midi.dmg" --wait --keychain-profile "$NOTARY_PROFILE"
    xcrun stapler staple "$DIST/RB2Midi.dmg"
fi
ditto -c -k --keepParent "$APP" "$DIST/RB2Midi.zip"

log "Done"
ls -lh "$DIST/RB2Midi.dmg" "$DIST/RB2Midi.zip"
