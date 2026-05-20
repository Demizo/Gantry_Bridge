#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

BUNDLE="build/linux/x64/release/bundle"
APPDIR="$REPO_ROOT/AppDir"
OUTPUT="GantryBridge-x86_64.AppImage"

echo "==> Building Flutter release..."
flutter build linux --release

echo "==> Creating AppDir structure..."
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin/lib" "$APPDIR/usr/lib" \
         "$APPDIR/usr/share/applications" \
         "$APPDIR/usr/share/icons/hicolor/256x256/apps"

echo "==> Copying Flutter bundle..."
cp "$BUNDLE/gantry_bridge"  "$APPDIR/usr/bin/gantry_bridge"
cp -r "$BUNDLE/lib/."       "$APPDIR/usr/bin/lib/"
cp -r "$BUNDLE/data"        "$APPDIR/usr/bin/data"

echo "==> Bundling native libraries..."
for lib in libserialport.so.0 libbluetooth.so.3; do
    lib_path="$(find /nix/store -maxdepth 5 -name "$lib" 2>/dev/null | grep -v '\-dev\b' | head -1)"
    if [ -z "$lib_path" ]; then
        echo "WARNING: $lib not found in /nix/store, skipping"
    else
        echo "    $lib -> $(dirname "$lib_path")"
        cp "$lib_path" "$APPDIR/usr/lib/$lib"
    fi
done

echo "==> Copying desktop file and icon..."
cp packaging/gantry_bridge.desktop "$APPDIR/gantry_bridge.desktop"
cp packaging/gantry_bridge.desktop "$APPDIR/usr/share/applications/gantry_bridge.desktop"
cp assets/logo.png "$APPDIR/gantry_bridge.png"
cp assets/logo.png "$APPDIR/usr/share/icons/hicolor/256x256/apps/gantry_bridge.png"

echo "==> Installing AppRun..."
cp packaging/appimage/AppRun "$APPDIR/AppRun"
chmod +x "$APPDIR/AppRun"

echo "==> Fetching AppImage runtime..."
RUNTIME="$(mktemp)"
curl -fsSL -o "$RUNTIME" \
    "https://github.com/AppImage/AppImageKit/releases/download/continuous/runtime-x86_64"

echo "==> Building squashfs..."
SQUASHFS="$(mktemp)"
mksquashfs "$APPDIR" "$SQUASHFS" -root-owned -noappend -comp zstd -quiet

echo "==> Assembling AppImage..."
cat "$RUNTIME" "$SQUASHFS" > "$OUTPUT"
chmod +x "$OUTPUT"
rm -f "$RUNTIME" "$SQUASHFS"

echo ""
echo "Done: $OUTPUT"
echo "Run on NixOS: appimage-run ./$OUTPUT"
