#!/bin/zsh
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="$PROJECT_DIR/ScreenAnnotator.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$PROJECT_DIR"

if [[ "$1" == "--universal" ]]; then
    echo "Building Universal Binary (arm64 + x86_64)..."
    swift build -c release --triple arm64-apple-macosx14.0 --disable-sandbox
    swift build -c release --triple x86_64-apple-macosx14.0 --disable-sandbox
    mkdir -p "$PROJECT_DIR/.build/universal"
    lipo -create \
        "$PROJECT_DIR/.build/arm64-apple-macosx/release/ScreenAnnotator" \
        "$PROJECT_DIR/.build/x86_64-apple-macosx/release/ScreenAnnotator" \
        -output "$PROJECT_DIR/.build/universal/ScreenAnnotator"
    BIN_PATH="$PROJECT_DIR/.build/universal/ScreenAnnotator"
else
    swift build -c release --disable-sandbox
    BIN_PATH="$PROJECT_DIR/.build/release/ScreenAnnotator"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/ScreenAnnotator"
chmod +x "$MACOS_DIR/ScreenAnnotator"

if [ -f "$PROJECT_DIR/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>ScreenAnnotator</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.ScreenAnnotator</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ScreenAnnotator</string>
    <key>CFBundleDisplayName</key>
    <string>屏幕批注</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>1.1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>屏幕批注需要录制屏幕权限，用于定格截图与导出带桌面背景的批注图片。</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE"
echo "Packaged: $APP_BUNDLE"
