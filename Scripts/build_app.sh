#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="FondueAndFergie"
BUNDLE_ID="com.local.fondueandfergie"
VERSION="1.0.0"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DMG_PATH="$BUILD_DIR/$APP_NAME-v$VERSION.dmg"
DMG_STAGING="$BUILD_DIR/dmg_staging"

cd "$ROOT_DIR"

echo "Building $APP_NAME (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [[ -d "$ROOT_DIR/Resources/Models" ]]; then
  mkdir -p "$APP_BUNDLE/Contents/Resources/Models"
  cp -R "$ROOT_DIR/Resources/Models/"* "$APP_BUNDLE/Contents/Resources/Models/"
fi

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>th</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ฟองดู &amp; เฟอกี้</string>
    <key>CFBundleDisplayName</key>
    <string>ฟองดู &amp; เฟอกี้</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

if [[ "${MAKE_DMG:-0}" == "1" ]]; then
  echo "Creating DMG installer at $DMG_PATH..."
  rm -rf "$DMG_STAGING" "$DMG_PATH"
  mkdir -p "$DMG_STAGING"
  cp -R "$APP_BUNDLE" "$DMG_STAGING/"
  ln -s /Applications "$DMG_STAGING/Applications"
  cat > "$DMG_STAGING/วิธีเปิดแอปครั้งแรก.txt" <<'TXT'
🐰 ฟองดู & เฟอกี้ (Fondue & Fergie) — กระต่าย 3D วิ่งเล่นบน Mac

วิธีติดตั้ง:
1. ลาก "FondueAndFergie.app" ไปวางในโฟลเดอร์ "Applications"
2. เปิดแอปจาก Applications (น้องจะโผล่บนหน้าจอ + มีไอคอน 🐰 บน Menu Bar ด้านบน)

กรณี macOS แจ้งเตือนว่าแอปไม่ได้ยืนยันตัวตน (เพราะเป็นแอปแจกฟรีไม่ได้ลง Apple Developer):
• วิธีที่ 1: ไปที่ System Settings → Privacy & Security → เลื่อนลงด้านล่างแล้วกด "Open Anyway"
• วิธีที่ 2 (ผ่าน Terminal): พิมพ์คำสั่ง
  xattr -cr /Applications/FondueAndFergie.app
  แล้วดับเบิลคลิกเปิดแอปได้เลย!

วิธีเล่นกับน้อง:
• วน/ถูเมาส์บนตัวน้อง = ลูบหัว (น้องหันหน้ามาหา ❤️)
• คลิก 1 ครั้ง = กระโดด Binky ✨
• ดับเบิลคลิก = ยืน 2 ขาอ้อน 🥺
• ลากค้าง = อุ้มน้องย้ายที่
• คลิกขวาที่ตัวน้อง หรือกด 🐰 บน Menu Bar = ให้อาหาร, โยนบอล, เป่าฟองสบู่, เลเซอร์, แต่งตัว, เก็บกวาดอึ/ฉี่
TXT

  hdiutil create \
    -volname "Fondue & Fergie" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
  rm -rf "$DMG_STAGING"
  echo "DMG ready: $DMG_PATH"
fi

echo "Done! App bundle ready at: $APP_BUNDLE"
