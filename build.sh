#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="SkillFloat"
BUILD_DIR="${SCRIPT_DIR}/dist"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
USER_APPS_DIR="${HOME}/Applications"

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

if [ -d "${SCRIPT_DIR}/assets/mascot" ]; then
    cp -f "${SCRIPT_DIR}/assets/mascot/"*.png "${APP_BUNDLE}/Contents/Resources/" 2>/dev/null || true
    for sub in loop loop_hover loop_poke loop_celebrate loop_sleepy loop_angry; do
        if [ -d "${SCRIPT_DIR}/assets/mascot/${sub}" ]; then
            mkdir -p "${APP_BUNDLE}/Contents/Resources/${sub}"
            cp -f "${SCRIPT_DIR}/assets/mascot/${sub}/"*.png "${APP_BUNDLE}/Contents/Resources/${sub}/" 2>/dev/null || true
        fi
    done
fi

cat > "${APP_BUNDLE}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>SkillFloat</string>
    <key>CFBundleIdentifier</key>
    <string>dev.skillfloat.prompthelper</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SkillFloat</string>
    <key>CFBundleDisplayName</key>
    <string>个人 Skills 管理助手 + Prompt Helper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "Compiling ${APP_NAME}..."
swiftc \
    -O \
    -swift-version 5 \
    -framework AppKit \
    -framework SwiftUI \
    -framework Carbon \
    "${SCRIPT_DIR}/Sources/main.swift" \
    -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

mkdir -p "${USER_APPS_DIR}"
rm -rf "${USER_APPS_DIR}/${APP_NAME}.app"
cp -R "${APP_BUNDLE}" "${USER_APPS_DIR}/${APP_NAME}.app"

echo "Built: ${APP_BUNDLE}"
echo "Installed: ${USER_APPS_DIR}/${APP_NAME}.app"
ls -lh "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
