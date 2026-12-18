#!/bin/sh
# Compila l'app (Apple Silicon i Intel) i la deixa a "Routa.app".
# Només calen les Command Line Tools: xcode-select --install
set -e
cd "$(dirname "$0")"
APP="Routa.app"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos14.4" -Xlinker -dead_strip \
    Sources/*.swift -o "$TMP/$arch"
  strip -x "$TMP/$arch"   # sense els símbols de depuració, ocupa menys de la meitat
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/Routa"
cp Resources/headphones.json Resources/translations.json Resources/AppIcon.icns LICENSE THIRD_PARTY.md "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <!-- Identificador antic: canviar-lo faria perdre els ajustos i els permisos. -->
  <key>CFBundleIdentifier</key><string>local.xm5eq</string>
  <key>CFBundleName</key><string>Routa</string>
  <key>CFBundleExecutable</key><string>Routa</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3.2</string>
  <key>CFBundleVersion</key><string>6</string>
  <key>CFBundleDevelopmentRegion</key><string>ca</string>
  <key>LSMinimumSystemVersion</key><string>14.4</string>
  <key>LSUIElement</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>Routa es connecta als teus auriculars per canviar la cancel·lació de soroll.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Routa fa servir Spotify o Música per fer les accions que has triat per als tocs.</string>
  <key>NSAudioCaptureUsageDescription</key>
  <string>Routa necessita capturar l'àudio del Mac per equalitzar-lo. No es grava ni s'envia res.</string>
</dict></plist>
PLIST
# Requisit fix: sense això macOS torna a demanar els permisos a cada compilació.
codesign --force --sign - -r='designated => identifier "local.xm5eq"' "$APP"
echo "Fet: $PWD/$APP"
