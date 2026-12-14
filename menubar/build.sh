#!/usr/bin/env bash
# Baut Wach.app, legt sie nach ~/Applications und startet sie neu.
set -eu
cd "$(dirname "$0")"

APP="build/Wach.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

# Ziel explizit: der Toolchain-Default (minos) kann neuer sein als das laufende System.
swiftc -O -target arm64-apple-macos13 -o "$APP/Contents/MacOS/Wach" main.swift

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>de.hugo.wach.menubar</string>
	<key>CFBundleName</key><string>Wach</string>
	<key>CFBundleExecutable</key><string>Wach</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

# Das Skript mitliefern: die Tablet-Befehle laufen als Benutzer und sollen nicht
# davon abhaengen, ob /usr/local/bin/wach (gehoert root) gerade aktuell ist.
mkdir -p "$APP/Contents/Resources"
cp ../wach "$APP/Contents/Resources/wach"
chmod 755 "$APP/Contents/Resources/wach"

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

mkdir -p "$HOME/Applications"
pkill -x Wach 2>/dev/null || true
rm -rf "$HOME/Applications/Wach.app"
cp -R "$APP" "$HOME/Applications/"
open "$HOME/Applications/Wach.app"
echo "Installiert und gestartet: $HOME/Applications/Wach.app"
