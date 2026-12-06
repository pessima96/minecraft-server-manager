#!/bin/zsh
# Сборка BlockHost.app (release).
#   ./scripts/build-app.sh            — под архитектуру этого Mac
#   ./scripts/build-app.sh --release  — universal (Apple Silicon + Intel) и zip для GitHub Releases
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE=0
[[ "${1:-}" == "--release" ]] && RELEASE=1

if (( RELEASE )); then
  echo "→ Компиляция (release, arm64 + x86_64)…"
  swift build -c release --product BlockHost --arch arm64 --arch x86_64
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/BlockHost"
else
  echo "→ Компиляция (release)…"
  swift build -c release --product BlockHost
  BIN=".build/release/BlockHost"
fi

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

if (( RELEASE )); then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  ZIP="build/BlockHost-${VERSION}-macOS.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
  echo "✓ Архив: $ZIP"
  shasum -a 256 "$ZIP"
else
  echo "  Установить: cp -R \"$APP\" /Applications/"
fi
