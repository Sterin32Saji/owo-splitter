#!/bin/bash
# Puts the engine and the licences beside the built app and packs it into dist/: a disk image for the Mac, a setup program and a
# zip for Windows, a package and a tar.gz for Linux, each with its checksum.
#   SIGN=<Developer ID> NOTARY=<notarytool profile> tool/bundle.sh    on a Mac: signed and checked by Apple, no warning at the first start
set -euo pipefail
cd "$(dirname "$0")/.."
V=$(sed -n 's/^version: *\([^+]*\).*/\1/p' app/pubspec.yaml)
N="OWO-Splitter-$V"
mkdir -p dist
case "$(uname -s)" in
  Darwin)
    APP="app/build/macos/Build/Products/Release/OWO Splitter.app"
    ALL=("$N-mac-${ARCH:-$(uname -m)}.dmg")
    mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/licences"
    cp build/engine/owo-split "$APP/Contents/MacOS/"
    cp build/engine/libstems.dylib build/engine/owo-play.dylib "$APP/Contents/Frameworks/"
    cp licences/* "$APP/Contents/Resources/licences/"
    # Without SIGN signed for itself only ("-"): the Mac then warns at the first start.
    SIG=(--force --sign "${SIGN:--}"); if [ -n "${SIGN:-}" ]; then SIG+=(--options runtime --timestamp); fi
    for f in "$APP/Contents/Frameworks/"*.dylib "$APP/Contents/Frameworks/"*.framework "$APP/Contents/MacOS/owo-split"; do codesign "${SIG[@]}" "$f"; done
    codesign "${SIG[@]}" --entitlements app/macos/Runner/Release.entitlements "$APP"
    codesign --verify --deep --strict "$APP"
    [ -x build/dmg/bin/dmgbuild ] || { python3 -m venv build/dmg; build/dmg/bin/pip -q install dmgbuild==2.0.0 ds_store==1.3.4 mac_alias==2.2.4; }
    build/dmg/bin/dmgbuild -s tool/installer/mac.py -D app="$APP" -D here=tool/installer "OWO Splitter" "dist/${ALL[0]}"
    if [ -n "${SIGN:-}" ]; then codesign --sign "$SIGN" --timestamp "dist/${ALL[0]}"; fi
    if [ -n "${NOTARY:-}" ]; then
      xcrun notarytool submit "dist/${ALL[0]}" --keychain-profile "$NOTARY" --wait
      xcrun stapler staple "dist/${ALL[0]}"
    fi ;;
  Linux)
    B=app/build/linux/x64/release/bundle
    ALL=("$N-linux-x64.deb" "$N-linux-x64.tar.gz")
    cp -P build/engine/* "$B/lib/"; mkdir -p "$B/licences"; cp licences/* "$B/licences/"
    tool/installer/linux.sh "$B" "$V" "dist/${ALL[0]}"
    tar -czf "dist/${ALL[1]}" --transform "s,^bundle,OWO-Splitter," -C "$(dirname "$B")" bundle ;;
  *)
    B=app/build/windows/x64/runner/Release
    ALL=("$N-windows-x64-setup.exe" "$N-windows-x64.zip")
    cp build/engine/* "$B/"; mkdir -p "$B/licences"; cp licences/* "$B/licences/"
    w() { cygpath -wa "$1"; }
    MSYS2_ARG_CONV_EXCL='*' "/c/Program Files (x86)/Inno Setup 6/ISCC.exe" /Qp "/DV=$V" "/DFrom=$(w "$B")" "/DOut=$(w dist)" "/DOutName=${ALL[0]%.exe}" \
      "/DIcon=$(w app/windows/runner/resources/app_icon.ico)" "$(w tool/installer/windows.iss)"
    HERE=$PWD; (cd "$B" && 7z a -tzip "$HERE/dist/${ALL[1]}" . >/dev/null) ;;
esac
cd dist
for F in "${ALL[@]}"; do if command -v shasum >/dev/null; then shasum -a 256 "$F" > "$F.sha256"; else sha256sum "$F" > "$F.sha256"; fi; done
ls -la
