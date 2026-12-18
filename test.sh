#!/bin/sh
# Compila i executa les proves. No toca ni el so ni els auriculars.
set -e
cd "$(dirname "$0")"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp Resources/headphones.json Resources/translations.json "$TMP/"
swiftc -O -swift-version 5 Sources/Language.swift Sources/DSP.swift Sources/Presets.swift Sources/Booster.swift \
  Sources/Isolation.swift Sources/Headphones.swift Sources/AudioEngine.swift Sources/Outputs.swift Sources/Automation.swift Tests/main.swift -o "$TMP/test"
"$TMP/test"
