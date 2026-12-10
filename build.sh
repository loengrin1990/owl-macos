#!/bin/bash
set -euo pipefail

src="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$src/build}"
app="$out/Сова.app"

if [[ "$(uname -s)" != Darwin ]]; then
    echo "Сборка поддерживается только на macOS." >&2
    exit 1
fi
if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
    echo "Установите инструменты разработчика Apple: xcode-select --install" >&2
    exit 1
fi

mkdir -p "$out"
temp="$(mktemp -d "$out/.sova.XXXXXXXX")"
trap 'rm -rf -- "$temp"' EXIT
staged="$temp/Сова.app"
mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"

MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/xcrun swiftc -swift-version 5 -O -module-cache-path "$temp/ModuleCache" \
    "$src/src/main.swift" -o "$staged/Contents/MacOS/Sova"
/usr/bin/xcrun swiftc -swift-version 5 -O -module-cache-path "$temp/ModuleCache" \
    "$src/src/icon.swift" -o "$temp/make-icon"
"$temp/make-icon" "$src/assets/sova.svg" "$temp/Sova.iconset"
/usr/bin/iconutil -c icns "$temp/Sova.iconset" -o "$staged/Contents/Resources/Sova.icns"
/usr/bin/install -m 644 "$src/src/Info.plist" "$staged/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$staged" >/dev/null
/usr/bin/codesign --verify --strict "$staged"

if [[ -e "$app" || -L "$app" ]]; then
    echo "Готовое приложение уже есть: $app. Уберите его или укажите другую папку сборки." >&2
    exit 1
fi
mv "$staged" "$app"
printf '%s\n' "$app"
