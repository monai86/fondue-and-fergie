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
  echo "Creating styled DMG installer at $DMG_PATH..."
  VOL_NAME="Fondue & Fergie"
  RW_DMG="$BUILD_DIR/$APP_NAME-rw.dmg"

  # Detach any existing mounted volume with the same name
  if [[ -d "/Volumes/$VOL_NAME" ]]; then
    hdiutil detach "/Volumes/$VOL_NAME" -force || true
  fi

  rm -rf "$DMG_STAGING" "$RW_DMG" "$DMG_PATH"
  mkdir -p "$DMG_STAGING/.background"
  cp -R "$APP_BUNDLE" "$DMG_STAGING/"
  ln -s /Applications "$DMG_STAGING/Applications"

  BG_NAME=""
  if [[ -f "$ROOT_DIR/Resources/dmg_bg.tiff" ]]; then
    cp "$ROOT_DIR/Resources/dmg_bg.tiff" "$DMG_STAGING/.background/bg.tiff"
    BG_NAME="bg.tiff"
  elif [[ -f "$ROOT_DIR/Resources/dmg_bg.png" ]]; then
    cp "$ROOT_DIR/Resources/dmg_bg.png" "$DMG_STAGING/.background/bg.png"
    BG_NAME="bg.png"
  fi

  if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$DMG_STAGING/.VolumeIcon.icns"
  fi

  # Create temporary read-write DMG so Finder can write .DS_Store layout & background
  hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "$RW_DMG"

  MOUNT_POINT="/Volumes/$VOL_NAME"
  hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" -mountpoint "$MOUNT_POINT" >/dev/null

  # Enable custom volume icon on Desktop/Finder
  if [[ -f "$MOUNT_POINT/.VolumeIcon.icns" ]] && command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT_POINT" || true
  fi

  # Style Finder window via AppleScript (660x420 artwork + 28px titlebar)
  if [[ -n "$BG_NAME" ]]; then
    osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    delay 1
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {220, 140, 880, 588}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:$BG_NAME"
    set position of item "$APP_NAME.app" of container window to {185, 222}
    set position of item "Applications" of container window to {475, 222}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
  fi

  sync
  hdiutil detach "$MOUNT_POINT" -force || true

  # Compress into final read-only UDZO DMG
  hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
  rm -rf "$DMG_STAGING" "$RW_DMG"
  echo "DMG ready: $DMG_PATH"
fi

echo "Done! App bundle ready at: $APP_BUNDLE"
