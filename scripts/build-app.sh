#!/bin/zsh
# Сборка BlockHost.app (release).
#   ./scripts/build-app.sh            — под архитектуру этого Mac
#   ./scripts/build-app.sh --release  — universal (Apple Silicon + Intel) и zip для GitHub Releases
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE=0
[[ "${1:-}" == "--release" ]] && RELEASE=1

# macOS решает по версии SDK в бинарнике, рисовать ли окно в новом стиле (Liquid Glass).
# Сборщик swiftbuild записывает туда минимальную версию системы (14.0), и приложение получает
# старый вид окна. Поэтому передаём линкеру настоящую версию SDK явно.
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print LSMinimumSystemVersion" Resources/Info.plist)
SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)
LINK_SDK=(-Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_OS" -Xlinker "$SDK_VERSION")

if (( RELEASE )); then
  echo "→ Компиляция (release, arm64 + x86_64, SDK $SDK_VERSION)…"
  swift build -c release --product BlockHost --arch arm64 --arch x86_64 "${LINK_SDK[@]}"
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/BlockHost"
else
  echo "→ Компиляция (release, SDK $SDK_VERSION)…"
  swift build -c release --product BlockHost "${LINK_SDK[@]}"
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

if ! otool -l "$APP/Contents/MacOS/BlockHost" | grep -A4 LC_BUILD_VERSION | grep -q "sdk $SDK_VERSION"; then
  echo "✗ В бинарник записан не тот SDK — окно будет в старом стиле:" >&2
  otool -l "$APP/Contents/MacOS/BlockHost" | grep -A4 LC_BUILD_VERSION | grep -E "minos|sdk" >&2
  exit 1
fi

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
