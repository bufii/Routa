#!/bin/sh
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp Resources/headphones.json "$TMP/"
cp tools/screenshots.swift "$TMP/main.swift"
swiftc -swift-version 5 $(ls Sources/*.swift | grep -v /App.swift) "$TMP/main.swift" -o "$TMP/shots"
"$TMP/shots" docs
