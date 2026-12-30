#!/bin/bash
# tool/page_version.sh 0.1.1: the download page offers this version. Only after its release is published: before that the links lead nowhere.
set -euo pipefail
cd "$(dirname "$0")/.."
NEW=$1
OLD=$(sed -nE 's/.*releases\/download\/v([0-9.]+)\/.*mac.*/\1/p' docs/index.html | head -1)
for f in "OWO-Splitter-$NEW-mac-arm64.dmg" "OWO-Splitter-$NEW-windows-x64-setup.exe" "OWO-Splitter-$NEW-linux-x64.deb" "OWO-Splitter-$NEW-windows-x64.zip" "OWO-Splitter-$NEW-linux-x64.tar.gz"; do
  curl -sfIL -o /dev/null "https://github.com/Sterin32Saji/owo-splitter/releases/download/v$NEW/$f" || { echo "not there: $f"; exit 1; }
done
OLD="$OLD" NEW="$NEW" perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' docs/index.html
grep -c "$NEW" docs/index.html
