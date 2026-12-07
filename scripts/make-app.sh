#!/bin/bash
# Empaqueta el binario como WhatsappDM.app (necesario para el permiso de Calendario
# vía EventKit). Uso: scripts/make-app.sh  ->  ./WhatsappDM.app
set -euo pipefail
cd "$(dirname "$0")/.."

APP="WhatsappDM.app"
BIN_NAME="whatsappdm"
BUNDLE_ID="com.dmassei.whatsappdm"

echo "› build release"
swift build -c release
BIN=".build/release/$BIN_NAME"

echo "› armando $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/$BIN_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>WhatsappDM</string>
    <key>CFBundleDisplayName</key><string>WhatsappDM</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$BIN_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCalendarsUsageDescription</key>
    <string>WhatsappDM agrega al Calendario los eventos que aprobás.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>WhatsappDM agrega al Calendario los eventos que aprobás.</string>
</dict>
</plist>
PLIST

echo "› firma ad-hoc (para que el permiso de Calendario persista)"
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "  (codesign omitido)"

echo "✓ listo: $APP"
echo "  abrir con:  open $APP"
echo "  nota: para leer la base de WhatsApp, dale Full Disk Access al binario en"
echo "        System Settings → Privacy & Security → Full Disk Access."
