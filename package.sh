#!/bin/sh
# Crea "dist/Routa.dmg": l'app, l'extensió de Chrome i les instruccions, llestos per passar a un altre Mac.
set -e
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "Routa.app/Contents/Info.plist")
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DIR="$STAGE/Routa"
mkdir -p "$DIR"
cp -R "Routa.app" "$DIR/"
ln -s /Applications "$DIR/Applications"
cp -R chrome-extension "$DIR/Chrome extension"
cp packaging/READ-ME-FIRST.txt "$DIR/READ ME FIRST.txt"
cp packaging/Com-s-instal-la.txt "$DIR/LLEGEIX-ME (català).txt"
mkdir -p dist
rm -f "dist/Routa $VERSION.dmg"
hdiutil create -quiet -volname "Routa" -srcfolder "$DIR" -fs HFS+ -format UDZO "dist/Routa $VERSION.dmg"
echo "Fet: $PWD/dist/Routa $VERSION.dmg"

# Windows, si hi ha el SDK de .NET 8 (o DOTNET apunta a l'executable).
DOTNET=${DOTNET:-dotnet}
if [ -d windows ] && command -v "$DOTNET" >/dev/null 2>&1; then
  OUT=$(mktemp -d)
  "$DOTNET" publish windows/Routa.csproj -c Release -o "$OUT" --nologo -v quiet
  mkdir -p "$STAGE/win/Routa"
  cp "$OUT/Routa.exe" "$STAGE/win/Routa/"
  cp windows/Com-s-instal-la.txt "$STAGE/win/Routa/Com s'instal·la.txt"
  cp -R chrome-extension "$STAGE/win/Routa/Extensió de Chrome"
  rm -f "dist/Routa per a Windows.zip" && rm -rf "$OUT"
  (cd "$STAGE/win" && zip -qr -X "$OLDPWD/dist/Routa per a Windows.zip" "Routa")
  echo "Fet: $PWD/dist/Routa per a Windows.zip"
else
  echo "Sense .NET: la versió de Windows no s'ha compilat."
fi
