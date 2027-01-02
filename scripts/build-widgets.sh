# Sourced by build-app.sh after the main executable is in place.
WIDGET_DIR="$CONTENTS/PlugIns/ThingsRemindersWidgets.appex/Contents"
WIDGET_BINARY="$WIDGET_DIR/MacOS/ThingsRemindersWidgets"
WIDGET_TEMP="$(mktemp -d "$BUILD_DIR/widget-build.XXXXXX")"
trap 'rm -rf "$WIDGET_TEMP"; if [[ -n "$PRESERVED_ICON" ]]; then rm -f "$PRESERVED_ICON"; fi' EXIT
HOST_ENTITLEMENTS="$WIDGET_TEMP/host.plist"
WIDGET_ENTITLEMENTS="$WIDGET_TEMP/widget.plist"
TEAM_ID=""
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    cp "$BIN_PATH" "$WIDGET_TEMP/team-probe"
    codesign --force --timestamp=none --sign "$SIGN_IDENTITY" "$WIDGET_TEMP/team-probe"
    TEAM_ID="$(codesign -dv "$WIDGET_TEMP/team-probe" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
fi
GROUP_ID=""
if [[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
    GROUP_ID="$TEAM_ID.$BUNDLE_ID.widgets"
else
    echo "==> Widget sharing requires a team signing identity. Building just the host."
    plutil -create xml1 "$HOST_ENTITLEMENTS"
    return 0
fi
mkdir -p "$WIDGET_DIR/MacOS" "$WIDGET_DIR/Resources"
plutil -create xml1 "$HOST_ENTITLEMENTS"
plutil -insert 'com\.apple\.security\.application-groups' -array "$HOST_ENTITLEMENTS"
plutil -insert 'com\.apple\.security\.application-groups.0' -string "$GROUP_ID" "$HOST_ENTITLEMENTS"
cp "$HOST_ENTITLEMENTS" "$WIDGET_ENTITLEMENTS"
plutil -insert 'com\.apple\.security\.app-sandbox' -bool YES "$WIDGET_ENTITLEMENTS"
plutil -insert 'com\.apple\.security\.personal-information\.calendars' -bool YES "$WIDGET_ENTITLEMENTS"
plutil -insert WorkspaceGroup -string "$GROUP_ID" "$CONTENTS/Info.plist"
cat > "$WIDGET_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDisplayName</key><string>ThingsReminders</string>
<key>CFBundleName</key><string>ThingsRemindersWidgets</string>
<key>CFBundleExecutable</key><string>ThingsRemindersWidgets</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID_XML.widgets</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>$APP_VERSION_XML</string>
<key>CFBundleVersion</key><string>$BUNDLE_VERSION_XML</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSRemindersFullAccessUsageDescription</key><string>从桌面小组件完成选中的提醒事项。</string>
<key>WorkspaceGroup</key><string>$GROUP_ID</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
</dict>
</dict></plist>
PLIST
plutil -lint "$WIDGET_DIR/Info.plist"
WIDGET_TARGET="$(uname -m)-apple-macosx14.0"
WIDGET_SOURCES=("$ROOT_DIR/Sources/ThingsRemindersCore/Models/WidgetSnapshot.swift" "$ROOT_DIR/Widgets/TodayWidget.swift")
printf '%s\n' "${WIDGET_SOURCES[@]}" > "$WIDGET_TEMP/sources"
printf '%s\n' '["AppIntent","AppEntity","AppEnum","AppShortcutsProvider"]' > "$WIDGET_TEMP/protocols.json"
printf '%s\n' "$WIDGET_TEMP/values.swiftconstvalues" > "$WIDGET_TEMP/values-list"
# LaunchServices must enter through Foundation before WidgetKit invokes the Swift bundle.
xcrun swiftc -target "$WIDGET_TARGET" -parse-as-library -application-extension -O -whole-module-optimization \
    -Xlinker -e -Xlinker _NSExtensionMain -framework Foundation \
    -module-name ThingsRemindersWidgets -D WIDGET_EXTENSION \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$WIDGET_TEMP/protocols.json" \
    -emit-const-values-path "$WIDGET_TEMP/values.swiftconstvalues" \
    "${WIDGET_SOURCES[@]}" -o "$WIDGET_BINARY"
xcrun appintentsmetadataprocessor --output "$WIDGET_DIR/Resources" \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --module-name ThingsRemindersWidgets --sdk-root "$(xcrun --show-sdk-path)" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" \
    --platform-family macOS --deployment-target 14.0 --target-triple "$WIDGET_TARGET" \
    --source-file-list "$WIDGET_TEMP/sources" --swift-const-vals-list "$WIDGET_TEMP/values-list"
codesign "${CODESIGN_ARGS[@]}" --entitlements "$WIDGET_ENTITLEMENTS" "$CONTENTS/PlugIns/ThingsRemindersWidgets.appex"
