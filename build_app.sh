#!/bin/bash
# Собирает Lumiloop.app рядом со скриптом. Полный Xcode не нужен.
set -euo pipefail
cd "$(dirname "$0")"

# В SDK 27 @State стал макросом, а его плагин есть только в Xcode. С SDK 26 хватает Command Line Tools.
SDK26=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
if [[ "$(xcode-select -p)" == *CommandLineTools* && -d "$SDK26" ]]; then
    export SDKROOT="$SDK26"
fi

# Иконка рисуется один раз, пока не изменится её скрипт.
if [[ ! -f .build/AppIcon.icns || Tools/make_icon.swift -nt .build/AppIcon.icns ]]; then
    ICONS="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONS" .build
    swift Tools/make_icon.swift "$ICONS"
    iconutil -c icns "$ICONS" -o .build/AppIcon.icns
fi

# UNIVERSAL=1 — одна программа для Apple Silicon и Intel, нужна для релизов.
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    for arch in arm64 x86_64; do
        swift build -c release --product Lumiloop --triple "$arch-apple-macosx14.0" --scratch-path ".build/$arch"
    done
    BINARY=.build/Lumiloop-universal
    lipo -create .build/{arm64,x86_64}/release/Lumiloop -output "$BINARY"
else
    swift build -c release --product Lumiloop
    BINARY=.build/release/Lumiloop
fi

APP=Lumiloop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Lumiloop"

cp .build/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Lumiloop</string>
    <key>CFBundleIdentifier</key><string>io.github.grazysmash.lumiloop</string>
    <key>CFBundleExecutable</key><string>Lumiloop</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleDevelopmentRegion</key><string>ru</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Ferily. MIT License</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppTransportSecurity</key>
    <dict><key>NSAllowsLocalNetworking</key><true/></dict>
    <key>NSLocalNetworkUsageDescription</key><string>Чтобы загружать обои с твоего сервера в домашней сети.</string>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"
echo "Готово: $PWD/$APP"
