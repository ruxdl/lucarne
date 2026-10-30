#!/bin/bash
# Prépare build/Lucarne.dmg à partager : app universelle (Apple silicon + Intel),
# raccourci vers Applications et guide d'installation.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=1 ./scripts/build-app.sh --no-install

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R build/Lucarne.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "scripts/Comment installer Lucarne.txt" "$STAGE/"

rm -f build/Lucarne.dmg
hdiutil create -volname "Lucarne" -srcfolder "$STAGE" -format UDZO -quiet build/Lucarne.dmg
echo "Prêt à partager : build/Lucarne.dmg ($(du -h build/Lucarne.dmg | cut -f1))"
