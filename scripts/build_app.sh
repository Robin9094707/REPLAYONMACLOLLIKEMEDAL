#!/usr/bin/env bash
# Builds "Simplex Recorder.app" (Universal: Apple Silicon + Intel), a .zip and a .dmg into ./dist
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Simplex Suite"
EXEC_NAME="SimplexRecorder"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
DIST="dist"
APP="$DIST/$APP_NAME.app"

echo "▶︎ Building $APP_NAME $VERSION ($BUILD_NUMBER)"
swift --version

DECK_TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$DECK_TEST_DIR"' EXIT
swiftc Sources/SimplexRecorder/Core/ReplayContinuity.swift scripts/test_replay.swift -o "$DECK_TEST_DIR/replay-tests"
"$DECK_TEST_DIR/replay-tests"
swiftc Sources/SimplexRecorder/Deck/DeckModels.swift \
  Sources/SimplexRecorder/Deck/DeckCustomization.swift \
  Sources/SimplexRecorder/Deck/DeckGridInput.swift \
  Sources/SimplexRecorder/Deck/MinecraftStatusPacket.swift scripts/test_deck.swift \
  -o "$DECK_TEST_DIR/deck-tests"
"$DECK_TEST_DIR/deck-tests"
swiftc Sources/SimplexRecorder/Deck/DeckCustomization.swift \
  Sources/SimplexRecorder/Deck/DeckArtworkStore.swift scripts/test_deck_artwork.swift \
  -o "$DECK_TEST_DIR/artwork-tests"
"$DECK_TEST_DIR/artwork-tests"

ARCH_FLAGS=(--arch arm64 --arch x86_64)
if [[ "${UNIVERSAL:-1}" != "1" ]]; then ARCH_FLAGS=(); fi

swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BIN_DIR/$EXEC_NAME" "$APP/Contents/MacOS/$EXEC_NAME"
cp "$BIN_DIR/SimplexWidgetRunner" "$APP/Contents/Helpers/SimplexWidgetRunner"
./scripts/test_widget_runner.sh "$APP/Contents/Helpers/SimplexWidgetRunner"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▶︎ Generating icon"
if swift scripts/make_icon.swift "$DIST/icon_1024.png"; then
  ICONSET="$DIST/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$DIST/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || echo "⚠︎ iconutil failed"
  rm -rf "$ICONSET"
else
  echo "⚠︎ Icon generation failed – continuing without icon"
fi

echo "▶︎ Signing (ad-hoc)"
codesign --force --sign - --identifier com.simplex.recorder.widget-runner "$APP/Contents/Helpers/SimplexWidgetRunner"
codesign --force --sign - --identifier com.simplex.recorder "$APP"
codesign --verify --deep --verbose "$APP"
lipo -info "$APP/Contents/MacOS/$EXEC_NAME" || true

echo "▶︎ Packaging"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/SimplexSuite-$VERSION.zip"

DMG_ROOT="$DIST/dmg"
mkdir -p "$DMG_ROOT"
cp -R "$APP" "$DMG_ROOT/"
ln -s /Applications "$DMG_ROOT/Programme"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_ROOT" -ov -format UDZO "$DIST/SimplexSuite-$VERSION.dmg"
rm -rf "$DMG_ROOT" "$DIST/icon_1024.png"

echo "✅ Done:"
ls -lh "$DIST"
