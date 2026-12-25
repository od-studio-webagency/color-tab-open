#!/bin/bash
# release 빌드 → build/ColorTab.app, 로컬 인증서(scripts/make-cert.sh)로 서명
set -euo pipefail
cd "$(dirname "$0")/.."
KC="$HOME/Library/Keychains/colortab-signing.keychain-db"
if ! security find-identity -p codesigning "$KC" 2>/dev/null | grep -q "ColorTab Local Signing"; then
  echo "서명 인증서가 없음: scripts/make-cert.sh 를 먼저 실행" >&2; exit 1
fi
# 개인 설정(번들 ID 등)은 저장소에 올리지 않는 scripts/local.env에 둔다
[ -f scripts/local.env ] && source scripts/local.env
BUNDLE_ID="${COLORTAB_BUNDLE_ID:-dev.colortab.ColorTab}"
swift build -c release --build-system native "$@"
APP=build/ColorTab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ColorTab "$APP/Contents/MacOS/ColorTab"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>ColorTab</string>
  <key>CFBundleDisplayName</key><string>ColorTab</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>ColorTab</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
security unlock-keychain -p "$(cat "$HOME/Library/Application Support/ColorTab/signing-keychain.pass")" "$KC"
codesign --force --sign "ColorTab Local Signing" --keychain "$KC" "$APP"
echo "$APP"
