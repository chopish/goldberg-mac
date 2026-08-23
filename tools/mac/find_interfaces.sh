#!/usr/bin/env bash
# List the Steamworks interface versions a game binary requests (macOS equivalent
# of gbe_fork's scripts/find_interfaces.sh). Useful when a very old game needs a
# steam_interfaces.txt next to its executable.
# usage: find_interfaces.sh <game-binary | directory>
set -euo pipefail
[ $# -eq 1 ] || { echo "usage: find_interfaces.sh <game-binary | directory>" >&2; exit 1; }
T="$1"

declare -a files=()
if [ -d "$T" ]; then
    while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$T" -type f -perm +111 -print0 2>/dev/null)
else
    files=("$T")
fi

for f in "${files[@]}"; do
    out="$(strings "$f" 2>/dev/null | grep -E '^Steam[A-Z][A-Za-z]+[0-9]{3}$' | sort -u || true)"
    if [ -n "$out" ]; then
        echo "# $f"
        echo "$out"
    fi
done
