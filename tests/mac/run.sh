#!/usr/bin/env bash
# Build + run the harness against the freshly built dylib, twice:
#   run 1 — init/apps/stats, unlock an achievement
#   run 2 --verify — confirm the achievement persisted to local storage
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GBE="$ROOT/goldberg_emulator"
DIST="$ROOT/dist"
RUN="$SCRIPT_DIR/run"

[ -f "$DIST/libsteam_api.dylib" ] || { echo "run build_mac/build.sh first" >&2; exit 1; }

rm -rf "$RUN"; mkdir -p "$RUN"
clang++ -std=c++17 -Wl,-rpath,@executable_path \
    -I "$GBE/sdk" "$SCRIPT_DIR/harness.cpp" -o "$RUN/harness" "$DIST/libsteam_api.dylib"
cp "$DIST/libsteam_api.dylib" "$RUN/"
# AppID 480 ("Spacewar") is Valve's official test application
printf '480\n' > "$RUN/steam_appid.txt"
# define one achievement so SetAchievement/StoreStats have a db entry to work with
mkdir -p "$RUN/steam_settings"
cat > "$RUN/steam_settings/achievements.json" <<'EOF'
[
  {
    "name": "GOLDBERG_MAC_TEST",
    "displayName": "Goldberg Mac Test Achievement",
    "hidden": "0"
  }
]
EOF

echo "=== run 1: init + unlock ==="
"$RUN/harness"
echo
echo "=== run 2: verify persistence ==="
"$RUN/harness" --verify
