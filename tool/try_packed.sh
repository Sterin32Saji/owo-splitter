#!/bin/bash
# tool/try_packed.sh [folder]: the engine of the packed app, or of one that is installed in [folder].
# The packed app's own engine is started where it lies: it must find its library, and say that the model is missing, not the library.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Darwin) D="${1:-app/build/macos/Build/Products/Release/OWO Splitter.app/Contents}"; P="$D/MacOS/owo-split" L="$D/Frameworks/libstems.dylib" ;;
  Linux) D="${1:-$PWD/app/build/linux/x64/release/bundle/lib}"; P="$D/owo-split" L="$D/libstems.so" ;;
  *) D="${1:-$PWD/app/build/windows/x64/runner/Release}"; P="$D/owo-split.exe" L="$(cygpath -w "$D/stems.dll")" ;;
esac
head -c 400044 /dev/zero > build/raw
ONE=build/quiet.wav
{ printf 'RIFF\x24\x1a\x06\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x02\x00\x44\xac\x00\x00\x10\xb1\x02\x00\x04\x00\x10\x00data\x00\x1a\x06\x00'; head -c 400000 build/raw; } > "$ONE"
OUT=$("$P" --lib "$L" --in "$ONE" --voice build/v.wav --model A:1:no-such-model.gguf 2>/dev/null || true)
echo "$OUT"
case "$OUT" in *'"error":"A:'*) echo "ok: the library is there" ;; *) echo "the packed engine does not work"; exit 1 ;; esac
case "$(uname -s)" in Darwin) Q="$D/Frameworks/owo-play.dylib" ;; Linux) Q="$D/owo-play.so" ;; *) Q="$D/owo-play.dll" ;; esac
[ -s "$Q" ] || { echo "the player is missing"; exit 1; }
echo "ok: the player is there"
