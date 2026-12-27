#!/usr/bin/env bash
# Build libsteam_api.dylib (Goldberg emulator for macOS, gbe_fork based).
#
# Usage: ./build.sh [arch...]        default: arm64
#   ARCH env var also works, e.g. ARCHS="arm64;x86_64" ./build.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEPS_DIR="$SCRIPT_DIR/deps"
TARBALLS="$DEPS_DIR/tarballs"
SRC="$DEPS_DIR/src"
BUILD="$SCRIPT_DIR/build"
DIST="$ROOT/dist"

# pinned: exact dependency tarballs gbe_fork builds with (branch third-party/deps/common)
DEPS_REPO="https://github.com/Detanup01/gbe_fork.git"
DEPS_BRANCH="third-party/deps/common"
DEPS_COMMIT="92a4a130262083c4e887155cbe6bcab99baf36ea"
DEP_NAMES=(zlib mbedtls curl protobuf opus portaudio libssq)

if [ $# -gt 0 ]; then ARCHS="$*"; fi
ARCHS="${ARCHS:-arm64}"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ -d "$ROOT/goldberg_emulator/dll" ] || die "vendored gbe_fork not found at $ROOT/goldberg_emulator"
for t in cmake ninja clang++ git tar codesign otool nm lipo install_name_tool; do
    command -v "$t" >/dev/null 2>&1 || die "required tool missing: $t (brew install cmake ninja)"
done

# ---------- 1. fetch dependency tarballs (once) ----------
if [ ! -f "$TARBALLS/.complete" ]; then
    say "Fetching dependency sources from pinned gbe_fork deps branch..."
    rm -rf "$DEPS_DIR/tarballs-repo"
    git init -q "$DEPS_DIR/tarballs-repo"
    git -C "$DEPS_DIR/tarballs-repo" remote add origin "$DEPS_REPO"
    git -C "$DEPS_DIR/tarballs-repo" fetch -q --depth 1 --filter=blob:none origin "$DEPS_COMMIT" \
        || die "failed to fetch pinned dependency commit $DEPS_COMMIT"
    git -C "$DEPS_DIR/tarballs-repo" sparse-checkout init --cone
    git -C "$DEPS_DIR/tarballs-repo" sparse-checkout set "${DEP_NAMES[@]}"
    git -C "$DEPS_DIR/tarballs-repo" checkout -q FETCH_HEAD
    mkdir -p "$TARBALLS"
    for d in "${DEP_NAMES[@]}"; do cp "$DEPS_DIR/tarballs-repo/$d/$d.tar.gz" "$TARBALLS/"; done
    rm -rf "$DEPS_DIR/tarballs-repo"
    touch "$TARBALLS/.complete"
fi

# ---------- 2. extract ----------
mkdir -p "$SRC"
for d in "${DEP_NAMES[@]}"; do
    if [ ! -d "$SRC/$d" ]; then
        say "Extracting $d..."
        tmp="$SRC/.$d.extract"; rm -rf "$tmp"; mkdir -p "$tmp"
        tar -xzf "$TARBALLS/$d.tar.gz" -C "$tmp"
        shopt -s nullglob; tops=("$tmp"/*); shopt -u nullglob
        if [ ${#tops[@]} -eq 1 ] && [ -d "${tops[0]}" ]; then
            mv "${tops[0]}" "$SRC/$d"; rmdir "$tmp"
        else
            mv "$tmp" "$SRC/$d"
        fi
    fi
done

# ---------- 3. build static deps ----------
say "Building static dependencies ($ARCHS)..."
cmake -S "$DEPS_DIR" -B "$DEPS_DIR/build" -G Ninja -DARCHS="$ARCHS" $( [ -n "${GBE_DEPS_EXTRA:-}" ] && echo $GBE_DEPS_EXTRA )
cmake --build "$DEPS_DIR/build"
[ -f "$SRC/../install/lib/libprotobuf.a" ] || die "protobuf did not install libprotobuf.a"

# ---------- 4. build the emulator ----------
say "Building libsteam_api.dylib ($ARCHS)..."
cmake -S "$SCRIPT_DIR" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DARCHS="$ARCHS" -DDEPS_PREFIX="$DEPS_DIR/install"
cmake --build "$BUILD"

# ---------- 5. stage, sign, verify ----------
mkdir -p "$DIST"
DYLIB="$BUILD/libsteam_api.dylib"
install_name_tool -id @rpath/libsteam_api.dylib "$DYLIB"
codesign -f -s - "$DYLIB" >/dev/null 2>&1
cp "$DYLIB" "$DIST/"
[ -f "$BUILD/generate_interfaces" ] && cp "$BUILD/generate_interfaces" "$DIST/"

say "Verification:"
echo "  architectures : $(lipo -archs "$DIST/libsteam_api.dylib")"
echo "  install name  : $(otool -D "$DIST/libsteam_api.dylib" | tail -1 | xargs)"
echo "  dynamic deps  :"
otool -L "$DIST/libsteam_api.dylib" | tail -n +2 | grep -v 'libsteam_api\.dylib' | sed 's/^/    /'
n_exports=$(nm -gU "$DIST/libsteam_api.dylib" | wc -l | tr -d ' ')
echo "  exported syms : $n_exports"
echo "  init family   :"
nm -gU "$DIST/libsteam_api.dylib" | grep -E ' _(SteamAPI_Init|SteamAPI_InitFlat|SteamAPI_InitSafe|SteamInternal_SteamAPI_Init|SteamInternal_GameServer_Init_V2|SteamAPI_Shutdown|SteamAPI_RestartAppIfNecessary)$' | awk '{print "    " $3}' || true

say "Done. Artifacts in $DIST:"
ls -lh "$DIST" | tail -n +2 | awk '{printf "  %-28s %s\n", $9, $5}'