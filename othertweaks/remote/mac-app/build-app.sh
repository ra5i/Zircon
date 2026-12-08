#!/bin/zsh
# Build "Zircon RC.app" (Release, arm64 + x86_64) into ../../build/mac/.
#   zsh build-app.sh
set -e
cd ${0:A:h}
VERSION=0.1.0 BUILD=1
out=../../build/mac; app="$out/Zircon RC.app"
swift build -c release --arch arm64 --arch x86_64
bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/ZirconRC
[ -e "$app" ] && mv "$app" "$out/.prev-$(date +%s).app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Zircon RC"
xcrun actool "Resources/Zircon RC.icon" --compile "$app/Contents/Resources" --platform macosx \
  --minimum-deployment-target 15.0 --app-icon "Zircon RC" --output-partial-info-plist "$out/icon-info.plist" >/dev/null
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>Zircon RC</string>
	<key>CFBundleDisplayName</key><string>Zircon RC</string>
	<key>CFBundleIdentifier</key><string>com.ra5i.zircon-rc.mac</string>
	<key>CFBundleExecutable</key><string>Zircon RC</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$BUILD</string>
	<key>CFBundleIconName</key><string>Zircon RC</string>
	<key>CFBundleIconFile</key><string>Zircon RC</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSHumanReadableCopyright</key><string>Zircon RC 0.1 beta</string>
</dict>
</plist>
PLIST
codesign --force --sign - --timestamp=none "$app"
echo "$app"
