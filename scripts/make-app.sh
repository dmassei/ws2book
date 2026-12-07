#!/bin/bash
# Empaqueta el binario como ws2book.app (necesario para el permiso de Calendario
# vía EventKit). Uso: scripts/make-app.sh  ->  ./ws2book.app
set -euo pipefail
cd "$(dirname "$0")/.."

APP="ws2book.app"
BIN_NAME="ws2book"
BUNDLE_ID="com.dmassei.ws2book"

echo "› build release"
swift build -c release
BIN=".build/release/$BIN_NAME"

echo "› armando $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$BIN_NAME"

# Ícono (si no existe el .icns, lo genera desde el script Swift)
if [ ! -f resources/AppIcon.icns ]; then
  echo "› generando ícono"
  swift scripts/make-icon.swift resources/icon-1024.png
  ICO=$(mktemp -d)/AppIcon.iconset; mkdir -p "$ICO"
  for pair in "16 16x16" "32 16x16@2x" "32 32x32" "64 32x32@2x" "128 128x128" \
              "256 128x128@2x" "256 256x256" "512 256x256@2x" "512 512x512"; do
    set -- $pair; sips -z "$1" "$1" resources/icon-1024.png --out "$ICO/icon_$2.png" >/dev/null
  done
  cp resources/icon-1024.png "$ICO/icon_512x512@2x.png"
  iconutil -c icns "$ICO" -o resources/AppIcon.icns
fi
cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>ws2book</string>
    <key>CFBundleDisplayName</key><string>ws2book</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$BIN_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCalendarsUsageDescription</key>
    <string>ws2book agrega al Calendario los eventos que aprobás.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>ws2book agrega al Calendario los eventos que aprobás.</string>
</dict>
</plist>
PLIST

echo "› firma ad-hoc (para que el permiso de Calendario persista)"
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "  (codesign omitido)"

echo "✓ listo: $APP"
echo "  abrir con:  open $APP"
echo "  nota: para leer la base de WhatsApp, dale Full Disk Access al binario en"
echo "        System Settings → Privacy & Security → Full Disk Access."
