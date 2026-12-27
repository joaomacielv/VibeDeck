#!/bin/zsh
# Compila o app Android e o app do Mac. Resultado em dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f ~/.vibedeck-toolchain/env.sh ] && source ~/.vibedeck-toolchain/env.sh
mkdir -p dist

echo "→ Android"
gradle -p android :app:assembleRelease -q --console=plain
cp android/app/build/outputs/apk/release/app-release.apk dist/VibeDeck.apk

echo "→ Mac"
swift build --package-path mac -c release
BIN=$(swift build --package-path mac -c release --show-bin-path)
APP=dist/VibeDeck.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/VibeDeck" "$APP/Contents/MacOS/"
cp dist/VibeDeck.apk "$APP/Contents/Resources/"
SET=$(mktemp -d)/AppIcon.iconset; mkdir -p "$SET"
swift scripts/icon.swift "$SET"
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.vibedeck.mac</string>
<key>CFBundleName</key><string>VibeDeck</string>
<key>CFBundleExecutable</key><string>VibeDeck</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>CFBundleLocalizations</key><array><string>pt-BR</string></array>
<key>VDApkVersion</key><integer>APKVERSION</integer>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSBonjourServices</key><array><string>_vibedeck._tcp</string></array>
<key>NSLocalNetworkUsageDescription</key><string>O VibeDeck usa a rede local para falar com o seu celular.</string>
<key>NSAppleEventsUsageDescription</key><string>Usado pelas teclas que controlam a música, alternam o modo escuro ou rodam automações.</string>
</dict></plist>
P
sed -i '' "s/APKVERSION/$(sed -n 's/.*versionCode = //p' android/app/build.gradle.kts)/" "$APP/Contents/Info.plist"
# Uma identidade estável preserva a permissão de Acessibilidade entre versões.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --options runtime --entitlements scripts/mac.entitlements --sign "${ID:--}" "$APP"
echo "✓ dist/VibeDeck.app e dist/VibeDeck.apk"
