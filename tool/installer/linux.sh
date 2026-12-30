#!/bin/bash
# tool/installer/linux.sh <bundle folder> <version> <file.deb>: a package that puts OWO Splitter into the menu of the desktop.
set -euo pipefail
B=$1 V=$2 OUT=$3 ID=dev.sterin.owo_splitter HERE=$(cd "$(dirname "$0")" && pwd)
R=$(mktemp -d); trap 'rm -r "$R"' EXIT
mkdir -p "$R/DEBIAN" "$R/opt" "$R/usr/bin" "$R/usr/share/applications" "$R/usr/share/icons/hicolor/256x256/apps" "$R/usr/share/doc/owo-splitter"
cp -a "$B" "$R/opt/owo-splitter"
ln -s /opt/owo-splitter/owo_splitter "$R/usr/bin/owo-splitter"
cp "$HERE/../../app/linux/icon.png" "$R/usr/share/icons/hicolor/256x256/apps/$ID.png"
cp "$HERE/../../licences/MODELS.md" "$R/usr/share/doc/owo-splitter/"
cat > "$R/usr/share/applications/$ID.desktop" <<E
[Desktop Entry]
Type=Application
Name=OWO Splitter
Comment=Takes the singer out of a song, on your own computer
Exec=/opt/owo-splitter/owo_splitter
Icon=$ID
Terminal=false
Categories=AudioVideo;Audio;
Keywords=karaoke;vocals;stems;music;
StartupWMClass=$ID
E
cat > "$R/DEBIAN/control" <<E
Package: owo-splitter
Version: $V
Architecture: amd64
Maintainer: OWO Splitter <91521416+Sterin32Saji@users.noreply.github.com>
Installed-Size: $(du -sk "$R/opt" | cut -f1)
Depends: libc6 (>= 2.35), libgtk-3-0 | libgtk-3-0t64, libstdc++6
Section: sound
Priority: optional
Homepage: https://sterin32saji.github.io/owo-splitter/
Description: Takes the singer out of a song
 Parts a song into its music and its voice on your own computer, for karaoke.
E
chmod -R u+rwX,go+rX,go-w "$R"
dpkg-deb --root-owner-group -Zxz --build "$R" "$OUT"
