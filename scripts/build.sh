#!/bin/zsh
# Builds the Android app and the Mac app. Output in dist/.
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
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>VDApkVersion</key><integer>APKVERSION</integer>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSBonjourServices</key><array><string>_vibedeck._tcp</string></array>
<key>NSLocalNetworkUsageDescription</key><string>VibeDeck uses the local network to talk to your phone.</string>
<key>NSAppleEventsUsageDescription</key><string>Used by keys that control music, switch dark mode or run automations.</string>
</dict></plist>
P
sed -i '' "s/APKVERSION/$(sed -n 's/.*versionCode = //p' android/app/build.gradle.kts)/" "$APP/Contents/Info.plist"
# Translations: the app's texts and macOS permission prompts.
cp -R i18n "$APP/Contents/Resources/"
python3 - "$APP/Contents" <<'P'
import json, pathlib, plistlib, sys
c = pathlib.Path(sys.argv[1]); p = c / "Info.plist"; info = plistlib.loads(p.read_bytes())
langs = {"en": {}} | {f.stem: json.loads(f.read_text("utf-8")) for f in sorted((c / "Resources/i18n").glob("*.json"))}
info["CFBundleLocalizations"] = list(langs)
for code, table in langs.items():
    d = c / "Resources" / f"{code}.lproj"; d.mkdir()
    keys = ["NSLocalNetworkUsageDescription", "NSAppleEventsUsageDescription"]
    (d / "InfoPlist.strings").write_bytes(plistlib.dumps({k: table.get(info[k], info[k]) for k in keys}))
p.write_bytes(plistlib.dumps(info))
P
# A stable identity keeps the Accessibility permission between versions.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --options runtime --entitlements scripts/mac.entitlements --sign "${ID:--}" "$APP"
echo "✓ dist/VibeDeck.app and dist/VibeDeck.apk"
