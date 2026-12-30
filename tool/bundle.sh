#!/bin/bash
# Puts the engine and the licences beside the built app and packs it: dist/OWO-Splitter-<version>-<system>.(zip|tar.gz)
set -euo pipefail
cd "$(dirname "$0")/.."
V=$(sed -n 's/^version: *\([^+]*\).*/\1/p' app/pubspec.yaml)
mkdir -p dist
case "$(uname -s)" in
  Darwin)
    APP="app/build/macos/Build/Products/Release/OWO Splitter.app"
    F="OWO-Splitter-$V-mac-${ARCH:-$(uname -m)}.zip"
    mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/licences"
    cp build/engine/owo-split "$APP/Contents/MacOS/"
    cp build/engine/libstems.dylib build/engine/owo-play.dylib "$APP/Contents/Frameworks/"
    cp licences/* "$APP/Contents/Resources/licences/"
    # Signed for itself only ("-"): an Apple Developer ID would take away the warning at the first start. SIGN=<identity> uses one.
    codesign --force --sign "${SIGN:--}" "$APP/Contents/Frameworks/libstems.dylib"
    codesign --force --sign "${SIGN:--}" "$APP/Contents/Frameworks/owo-play.dylib"
    codesign --force --sign "${SIGN:--}" "$APP/Contents/MacOS/owo-split"
    codesign --force --sign "${SIGN:--}" --entitlements app/macos/Runner/Release.entitlements "$APP"
    codesign --verify --deep --strict "$APP"
    ditto -c -k --keepParent "$APP" "dist/$F" ;;
  Linux)
    B=app/build/linux/x64/release/bundle
    F="OWO-Splitter-$V-linux-x64.tar.gz"
    cp -P build/engine/* "$B/lib/"; mkdir -p "$B/licences"; cp licences/* "$B/licences/"
    tar -czf "dist/$F" --transform "s,^bundle,OWO-Splitter," -C "$(dirname "$B")" bundle ;;
  *)
    B=app/build/windows/x64/runner/Release
    F="OWO-Splitter-$V-windows-x64.zip"
    cp build/engine/* "$B/"; mkdir -p "$B/licences"; cp licences/* "$B/licences/"
    HERE=$PWD; (cd "$B" && 7z a -tzip "$HERE/dist/$F" . >/dev/null) ;;
esac
cd dist; if command -v shasum >/dev/null; then shasum -a 256 "$F" > "$F.sha256"; else sha256sum "$F" > "$F.sha256"; fi
ls -la
