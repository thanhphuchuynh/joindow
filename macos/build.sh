#!/bin/zsh
# Builds dist/Joindow.app. Needs only Apple's command line tools.
# Set JOINDOW_SIGN_ID to a code signing identity to keep the Accessibility permission between builds.
set -e
cd "${0:A:h}"
swift build -c release --product Joindow
app=dist/Joindow.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Joindow" "$app/Contents/MacOS/Joindow"
# Swift's build tool says the app was made with the oldest macOS it runs on, and then newer ones draw old controls. Say the truth.
vtool -set-build-version macos "$(plutil -extract LSMinimumSystemVersion raw Info.plist)" "$(xcrun --show-sdk-version)" -replace -output "$app/Contents/MacOS/Joindow" "$app/Contents/MacOS/Joindow" 2>/dev/null
cp Info.plist "$app/Contents/Info.plist"
cp Joindow.icns "$app/Contents/Resources/Joindow.icns"
if [[ -n "$JOINDOW_DEV" ]]; then
  # Identify the app by its bundle id alone, so the permission survives rebuilds.
  # Any app could claim that id, so never share a build made this way.
  codesign --force --sign - -r='designated => identifier "app.joindow.Joindow"' "$app"
else
  codesign --force --timestamp=none ${JOINDOW_SIGN_KEYCHAIN:+--keychain} ${JOINDOW_SIGN_KEYCHAIN:+"$JOINDOW_SIGN_KEYCHAIN"} --sign "${JOINDOW_SIGN_ID:--}" "$app"
fi
echo "Built $PWD/$app"
