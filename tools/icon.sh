#!/bin/sh
# Torna a fer Resources/AppIcon.icns i docs/icona.png a partir de tools/icon.swift.
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swift tools/icon.swift "$TMP/AppIcon.iconset" docs/icona.png
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Fet: Resources/AppIcon.icns i docs/icona.png"
