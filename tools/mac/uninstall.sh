#!/usr/bin/env bash
# Undo tools/mac/install.sh — restore a game's original libsteam_api.dylib.
# usage: uninstall.sh <Game.app | game-directory>
set -euo pipefail

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ $# -eq 1 ] || { echo "usage: uninstall.sh <Game.app | game-directory>" >&2; exit 1; }
APP_PATH="${1%/}"

if [[ "$APP_PATH" == *.app && -d "$APP_PATH" ]]; then
    exe_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_PATH/Contents/Info.plist" 2>/dev/null) \
        || die "cannot read CFBundleExecutable"
    EXE_DIR="$(cd "$APP_PATH/Contents/MacOS" && pwd)"
elif [ -d "$APP_PATH" ]; then
    EXE_DIR="$(cd "$APP_PATH" && pwd)"
else
    die "not a directory: $APP_PATH"
fi

MARKER="$EXE_DIR/.goldberg_mac_install"
[ -f "$MARKER" ] || die "no goldberg install marker in $EXE_DIR — nothing to uninstall"

TARGET="$(sed -n 's/^target=//p' "$MARKER")"
created_appid="$(sed -n 's/^created_appid=//p' "$MARKER")"

BACKUP="$TARGET.goldberg-backup"
if [ -f "$BACKUP" ]; then
    cp -p "$BACKUP" "$TARGET"
    rm -f "$BACKUP"
    say "original restored: $TARGET"
else
    rm -f "$TARGET"
    say "goldberg dylib removed: $TARGET"
fi

if [ "$created_appid" = "1" ]; then
    rm -f "$EXE_DIR/steam_appid.txt"
fi
rm -f "$MARKER"

if [[ "$APP_PATH" == *.app ]]; then
    codesign --force --deep --sign - "$APP_PATH" >/dev/null 2>&1 || true
fi
say "done"
