#!/bin/bash
# Installs what was packed as a person would, starts it where it then lies, takes a picture of its window (build/seen) and removes it again.
# For computers that are thrown away afterwards (GitHub); on a Mac it installs nothing, it only looks into the disk image.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/seen
gone() { [ ! -e "$1" ] || { echo "still there: $1"; exit 1; }; }
case "$(uname -s)" in
  Darwin)
    M=build/disk; mkdir -p "$M"
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$M" dist/*.dmg
    trap 'hdiutil detach -quiet "$M"' EXIT
    [ "$(readlink "$M/Applications")" = /Applications ] && [ -s "$M/.DS_Store" ] && ls -a "$M"
    codesign --verify --deep --strict "$M/OWO Splitter.app"
    tool/try_packed.sh "$M/OWO Splitter.app/Contents" ;;
  Linux)
    sudo apt-get install -y ./dist/*.deb desktop-file-utils xvfb imagemagick >/dev/null
    desktop-file-validate /usr/share/applications/dev.sterin.owo_splitter.desktop
    tool/try_packed.sh /opt/owo-splitter/lib
    xvfb-run -s "-screen 0 1280x800x24" bash -c 'owo-splitter & P=$!; sleep 15; kill -0 $P && import -window root build/seen/linux.png; kill $P'
    sudo dpkg -r owo-splitter; gone /opt/owo-splitter/owo_splitter; gone /usr/bin/owo-splitter ;;
  *)
    MSYS2_ARG_CONV_EXCL='*' ./dist/*-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
    D="$(cygpath -u "$LOCALAPPDATA")/Programs/OWO Splitter"
    ls "$D" "$(cygpath -u "$APPDATA")/Microsoft/Windows/Start Menu/Programs/OWO Splitter.lnk"
    tool/try_packed.sh "$D"
    "$D/owo_splitter.exe" & P=$!
    sleep 15; kill -0 $P
    powershell -NoProfile -Command 'Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object System.Drawing.Bitmap $b.Width,$b.Height; [System.Drawing.Graphics]::FromImage($i).CopyFromScreen(0,0,0,0,$i.Size); $i.Save("$PWD\build\seen\windows.png")'
    kill $P; sleep 2
    MSYS2_ARG_CONV_EXCL='*' "$D/unins000.exe" /VERYSILENT /SUPPRESSMSGBOXES; sleep 5
    gone "$D/owo_splitter.exe" ;;
esac
echo "ok: the installer works"
