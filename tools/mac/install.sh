#!/usr/bin/env bash
# Install the Goldberg libsteam_api.dylib into a game you own.
#
# usage: install.sh <Game.app | game-directory> [appid]
#
# - locates the game's original libsteam_api.dylib via the executable's load commands
# - backs it up next to itself (<name>.goldberg-backup)
# - copies the Goldberg dylib in its place and ad-hoc signs it
# - writes steam_appid.txt next to the game binary
# - re-signs the app bundle (ad-hoc) and clears quarantine attributes
#
# Restore the original at any time with uninstall.sh.
set -euo pipefail

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ $# -ge 1 ] || { echo "usage: install.sh <Game.app | game-directory> [appid]" >&2; exit 1; }
APP_PATH="${1%/}"
shift || true
APPID="${1:-}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DYLIB="${GOLDBERG_DYLIB:-$REPO_ROOT/dist/libsteam_api.dylib}"
[ -f "$DYLIB" ] || die "goldberg dylib not found: $DYLIB — run build_mac/build.sh first"

# ---------- locate the game executable ----------
if [[ "$APP_PATH" == *.app && -d "$APP_PATH" ]]; then
    exe_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_PATH/Contents/Info.plist" 2>/dev/null) \
        || die "cannot read CFBundleExecutable from $APP_PATH/Contents/Info.plist"
    EXE="$APP_PATH/Contents/MacOS/$exe_name"
    [ -x "$EXE" ] || die "bundle executable not found: $EXE"
elif [ -d "$APP_PATH" ]; then
    EXE=""
    while IFS= read -r -d '' f; do
        if otool -L "$f" 2>/dev/null | grep -q 'libsteam_api'; then EXE="$f"; break; fi
    done < <(find "$APP_PATH" -maxdepth 2 -type f -perm +111 -print0 2>/dev/null)
    [ -n "$EXE" ] || die "no executable in $APP_PATH links against libsteam_api"
else
    die "not a directory: $APP_PATH"
fi
EXE_DIR="$(cd "$(dirname "$EXE")" && pwd)"
say "game executable : $EXE"

# ---------- resolve where the linked libsteam_api.dylib lives ----------
ref="$(otool -L "$EXE" 2>/dev/null | grep -m1 'libsteam_api' | awk '{print $1}')"
[ -n "$ref" ] || die "executable does not reference libsteam_api — this game may not use Steamworks"

expand_prefix() { # <path> <dir-of-exe>
    local p="$1" d="$2"
    p="${p//@executable_path/$d}"
    p="${p//@loader_path/$d}"
    printf '%s' "$p"
}

libname="$(basename "$ref")"
declare -a candidates=()
case "$ref" in
    @rpath/*)
        while IFS= read -r rp; do
            [ -n "$rp" ] || continue
            rp="$(expand_prefix "$rp" "$EXE_DIR")"
            candidates+=("$rp/$libname")
        done < <(otool -l "$EXE" | awk '/cmd LC_RPATH/{f=1} f && /path /{sub(/^ *path /,""); print; f=0}')
        ;;
    @executable_path/*|@loader_path/*)
        candidates+=("$(expand_prefix "$ref" "$EXE_DIR")")
        ;;
    /*) candidates+=("$ref") ;;
    *)  candidates+=("$EXE_DIR/$ref") ;;
esac
candidates+=("$EXE_DIR/$libname" "$EXE_DIR/../Frameworks/$libname")

TARGET=""
for c in "${candidates[@]}"; do
    if [ -f "$c" ]; then TARGET="$c"; break; fi
done
if [ -z "$TARGET" ]; then
    # dylib missing entirely — put it in the first usable rpath dir, else next to the exe
    TARGET="$EXE_DIR/$libname"
    for c in "${candidates[@]}"; do
        d="$(dirname "$c")"
        if [ -d "$d" ]; then TARGET="$c"; break; fi
    done
    say "no original libsteam_api found — installing to $TARGET"
fi
say "steam api lib   : $TARGET"

# ---------- app id ----------
if [ -z "$APPID" ]; then
    if [ -f "$EXE_DIR/steam_appid.txt" ]; then
        APPID="$(tr -d '[:space:]' < "$EXE_DIR/steam_appid.txt")"
    else
        printf 'Steam AppID for this game (https://steamcommunity.com/app/<id>): '
        read -r APPID
    fi
fi
echo "$APPID" | grep -Eq '^[0-9]+$' || die "invalid appid: '$APPID'"

# ---------- backup + install ----------
BACKUP="$TARGET.goldberg-backup"
if [ -f "$TARGET" ] && [ ! -f "$BACKUP" ]; then
    cp -p "$TARGET" "$BACKUP"
    say "original backed up: $BACKUP"
fi
cp "$DYLIB" "$TARGET"
codesign -f -s - "$TARGET" >/dev/null 2>&1
say "goldberg dylib installed + ad-hoc signed"

# ---------- steam_appid.txt ----------
created_appid=0
if [ ! -f "$EXE_DIR/steam_appid.txt" ]; then created_appid=1; fi
printf '%s\n' "$APPID" > "$EXE_DIR/steam_appid.txt"

# marker for uninstall.sh
printf 'target=%s\ncreated_appid=%s\nappid=%s\n' "$TARGET" "$created_appid" "$APPID" \
    > "$EXE_DIR/.goldberg_mac_install"

# ---------- re-sign the whole bundle so Library Validation stays happy ----------
if [[ "$APP_PATH" == *.app ]]; then
    codesign --force --deep --sign - "$APP_PATH" >/dev/null 2>&1 || say "warning: could not re-sign $APP_PATH"
    xattr -dr com.apple.quarantine "$APP_PATH" 2>/dev/null || true
fi

say "done. steam_appid.txt = $APPID"
say "launch the game — Steam does NOT need to be running."
say "to restore the original: tools/mac/uninstall.sh '$APP_PATH'"
