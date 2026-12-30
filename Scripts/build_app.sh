#!/bin/zsh
# Build MacKeeper as a menu-bar-only .app bundle.
# Usage: Scripts/build_app.sh debug|release
set -euo pipefail

config="${1:-release}"
if [[ "$config" != "debug" && "$config" != "release" ]]; then
  echo "Usage: $0 debug|release" >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

swift build -c "$config"
bin_dir="$(swift build -c "$config" --show-bin-path)"
executable="$bin_dir/MacKeeperApp"
if [[ ! -x "$executable" ]]; then
  echo "Missing executable: $executable" >&2
  exit 1
fi

if [[ "$config" == "debug" ]]; then
  app_name="MacKeeper Debug.app"
  bundle_id="com.yx.mackeeper.debug"
  display_name="MacKeeper Debug"
else
  app_name="MacKeeper.app"
  bundle_id="com.yx.mackeeper"
  display_name="MacKeeper"
fi

dist="$root/dist"
app="$dist/$app_name"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
if [[ -d "$root/Resources" ]]; then
  cp -R "$root/Resources/." "$app/Contents/Resources/"
fi
cp "$executable" "$app/Contents/MacOS/MacKeeperApp"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleExecutable</key><string>MacKeeperApp</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$display_name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.2</string>
  <key>CFBundleVersion</key><string>5</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$app" >/dev/null 2>&1 || {
  echo "Ad-hoc codesign failed for $app" >&2
  exit 1
}

echo "Built: $app"
