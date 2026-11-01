#!/bin/bash
# Compile Lucarne, l'emballe en Lucarne.app (sans icône Dock, signée localement),
# puis l'installe dans ~/Applications et la relance.
#   --no-install   compile seulement (dans build/)
#   UNIVERSAL=1    binaire pour Mac Apple silicon et Intel (pour partager l'app)
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Lucarne"
BUNDLE_ID="com.ruxdl.lucarne"
VERSION="1.1"
CONFIG="${CONFIG:-release}"

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    swift build -c "$CONFIG" --arch arm64 --arch x86_64
    BINARY="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)/$NAME"
else
    swift build -c "$CONFIG"
    BINARY="$(swift build -c "$CONFIG" --show-bin-path)/$NAME"
fi

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>
    <string>$NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "OK : $APP ($(lipo -archs "$APP/Contents/MacOS/$NAME"))"

# Installation dans ~/Applications : un emplacement stable, que l'ouverture au démarrage
# retrouve même si le dossier du projet bouge.
if [[ "${1:-}" != "--no-install" ]]; then
    DEST="$HOME/Applications/$NAME.app"
    mkdir -p "$HOME/Applications"
    pkill -x "$NAME" && sleep 0.5 || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    # Pour que le Finder affiche tout de suite la nouvelle icône.
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" || true
    open "$DEST" --args --quiet # pas de fenêtre de bienvenue après un build
    echo "Installé et lancé : $DEST"
fi
