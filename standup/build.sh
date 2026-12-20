#!/bin/sh
set -eu
cd "$(dirname "$0")"
dest="${1:?Supply a new app bundle path}"
test ! -e "$dest" || { echo 'Destination exists' >&2; exit 1; }
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
cp ../assets/standup.html "$dest/Contents/Resources/"
cp test.js "$dest/Contents/Resources/"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Checklist</string>
<key>CFBundleIdentifier</key><string>local.nafis.organizer.standup</string>
<key>CFBundleShortVersionString</key><string>2.6.2</string>
<key>CFBundleVersion</key><string>21</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>local.nafis.organizer.capture</string>
<key>CFBundleURLSchemes</key><array><string>nafis-standup</string></array>
</dict></array>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleExecutable</key><string>Standup</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
ext="$dest/Contents/PlugIns/OrganizerWidget.appex"
mkdir -p "$ext/Contents/MacOS"
cp widget/Info.plist "$ext/Contents/Info.plist"
target="$(uname -m)-apple-macosx14.0"
# WidgetKit launches this as an app extension through Foundation.
swiftc -DORGANIZER_WIDGET -swift-version 6 -warnings-as-errors -parse-as-library -application-extension -target "$target" \
  -Xlinker -e -Xlinker _NSExtensionMain \
  widget/Snapshot.swift ../apple/Palette.swift ../apple/Appearance.swift ../apple/SharedList.swift widget/Design.swift widget/OrganizerWidget.swift -o "$ext/Contents/MacOS/OrganizerWidget"
nm -uj "$ext/Contents/MacOS/OrganizerWidget" | grep -qx '_NSExtensionMain' || {
  echo 'Missing macOS extension entry point' >&2
  exit 1
}
codesign --force --sign - --entitlements widget/Widget.entitlements "$ext"
swiftc -swift-version 6 -warnings-as-errors -target "$target" widget/Snapshot.swift ../apple/Palette.swift ../apple/Appearance.swift ChecklistStore.swift ../apple/SharedList.swift History.swift Proposals.swift Suggestions.swift Repository.swift Brief.swift StorageUI.swift ReviewUI.swift main.swift -o "$dest/Contents/MacOS/Standup"
codesign --force --sign - "$dest"
codesign --verify --deep --strict "$dest"
