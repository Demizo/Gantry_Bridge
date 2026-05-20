#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

MANIFEST="packaging/flatpak/com.gantry.GantryBridge.yml"
BUILD_DIR="flatpak-build"
REPO_DIR="flatpak-repo"
BUNDLE="GantryBridge.flatpak"

echo "==> Checking Flatpak runtime..."
if ! flatpak info org.freedesktop.Sdk//24.08 >/dev/null 2>&1; then
    echo "    Installing org.freedesktop.Platform/Sdk 24.08 from Flathub..."
    flatpak remote-add --user --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install --user --noninteractive flathub \
        org.freedesktop.Platform//24.08 \
        org.freedesktop.Sdk//24.08
fi

echo "==> Building Flutter release..."
flutter build linux --release

echo "==> Running flatpak-builder..."
flatpak-builder \
    --user \
    --repo="$REPO_DIR" \
    --force-clean \
    "$BUILD_DIR" \
    "$MANIFEST"

echo "==> Creating .flatpak bundle..."
flatpak build-bundle "$REPO_DIR" "$BUNDLE" com.gantry.GantryBridge

echo ""
echo "Done: $BUNDLE"
echo ""
echo "Install (requires services.flatpak.enable = true in NixOS config):"
echo "  flatpak install --user ./$BUNDLE"
echo "Run:"
echo "  flatpak run com.gantry.GantryBridge"
