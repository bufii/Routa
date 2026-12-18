#!/bin/sh
# Torna a fer Resources/AppIcon.icns i docs/icona.png a partir de tools/icon.swift.
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swift tools/icon.swift "$TMP/AppIcon.iconset" docs/icona.png
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
# Les icones de l'extensió de Chrome.
cp "$TMP/AppIcon.iconset/icon_16x16.png" chrome-extension/icons/16.png
cp "$TMP/AppIcon.iconset/icon_32x32.png" chrome-extension/icons/32.png
cp "$TMP/AppIcon.iconset/icon_128x128.png" chrome-extension/icons/128.png
sips -z 48 48 "$TMP/AppIcon.iconset/icon_256x256.png" --out chrome-extension/icons/48.png >/dev/null
echo "Fet: Resources/AppIcon.icns, docs/icona.png i chrome-extension/icons"
