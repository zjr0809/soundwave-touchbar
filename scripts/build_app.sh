#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SoundWaveTouchBar"
APP_PATH="$ROOT_DIR/outputs/$APP_NAME.app"
ZIP_PATH="$ROOT_DIR/outputs/$APP_NAME-macOS-universal.zip"

cd "$ROOT_DIR"

echo "1/5  生成应用图标"
swift scripts/make_icon.swift "$ROOT_DIR"

ICONSET="$ROOT_DIR/work/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
SOURCE_ICON="$ROOT_DIR/work/AppIcon.png"

for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$SOURCE_ICON" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE=$((SIZE * 2))
    sips -z "$DOUBLE" "$DOUBLE" "$SOURCE_ICON" --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$ROOT_DIR/work/AppIcon.icns"

echo "2/5  编译 release（arm64 + x86_64）"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "3/5  组装 .app"
rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$BIN_DIR/TouchBarAudioVisualizer" "$APP_PATH/Contents/MacOS/"
cp "$ROOT_DIR/Support/Info.plist" "$APP_PATH/Contents/Info.plist"
cp "$ROOT_DIR/work/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

echo "4/5  临时签名"
codesign --force --deep --sign - --timestamp=none "$APP_PATH"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

echo "5/5  打包压缩文件"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent --sequesterRsrc "$APP_PATH" "$ZIP_PATH"

echo ""
echo "构建完成："
echo "  $APP_PATH"
echo "  $ZIP_PATH"
