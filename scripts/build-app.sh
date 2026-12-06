#!/bin/zsh
# Сборка BlockHost.app (release). Использование: ./scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "→ Компиляция (release)…"
swift build -c release --product BlockHost
BIN=".build/release/BlockHost"

APP="build/BlockHost.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BlockHost"
strip -x "$APP/Contents/MacOS/BlockHost" 2>/dev/null || true
cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "→ Иконка…"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$BIN" --render-icon build/icon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "→ Подпись (ad-hoc)…"
codesign --force --deep --sign - "$APP"

echo "✓ Готово: $APP"
echo "  Установить: cp -R \"$APP\" /Applications/"
