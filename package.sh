#!/usr/bin/env bash
# Package a distributable release zip (license compliance included).
# Used by hand, by the VS Code task, and by CI.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GBE="$ROOT/goldberg_emulator"

[ -f "$ROOT/dist/libsteam_api.dylib" ] || { echo "run build_mac/build.sh first" >&2; exit 1; }

VERSION="$(git -C "$ROOT" describe --tags --always 2>/dev/null || date +%Y.%m.%d)"
STAGE="$ROOT/goldberg-release"
ZIP="$ROOT/goldberg-mac-$VERSION.zip"

rm -rf "$STAGE" "$ZIP"
mkdir -p "$STAGE/tools"

cp "$ROOT/dist/libsteam_api.dylib" "$ROOT/dist/generate_interfaces" "$STAGE/"
cp "$ROOT"/tools/mac/*.sh "$STAGE/tools/"
cp "$ROOT/README.md" "$ROOT/UPSTREAM.md" "$ROOT/patches/0001-macos-port.patch" "$STAGE/"
# LGPL + dependency licenses must ship with binaries
cp "$GBE/LICENSE" "$STAGE/LICENSE"
cp "$GBE/CREDITS.md" "$STAGE/CREDITS.md"

cat > "$STAGE/QUICKSTART.txt" <<'EOF'
Goldberg Emulator for macOS (games you own only)
=================================================

1. Find your game's App ID: open its Steam store page,
   the number in the URL (store.steampowered.com/app/<ID>/...) is it.
2. In Terminal:   ./tools/install.sh /path/to/Game.app <ID>
3. Launch the game. Steam does NOT need to be installed or running.

Remove:          ./tools/uninstall.sh /path/to/Game.app

This build is arm64-only (Apple Silicon). Full docs in README.md.
EOF

(cd "$ROOT" && zip -qr "$ZIP" "$(basename "$STAGE")")
echo "packaged: $ZIP"
ls -lh "$ZIP" | awk '{print $5, $9}'
