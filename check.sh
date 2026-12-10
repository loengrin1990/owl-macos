#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
app="$(/bin/bash "$src/build.sh" "$temp")"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
"$app/Contents/MacOS/Sova" --self-test
