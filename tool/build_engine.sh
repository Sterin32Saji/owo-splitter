#!/bin/bash
# The separation program and its library, built from source for this computer (macOS, Linux, Windows with Git Bash).
#   tool/build_engine.sh            → build/engine/ holds what the app needs beside itself
# Needs: git, cmake, a C++ compiler; on Linux and Windows also the Vulkan SDK, for graphics chips.
set -euo pipefail
cd "$(dirname "$0")/.."
PIN=ca26fa9f61be1a747d5534abb53c2f8344bde26c   # stems.cpp: read what changed before moving this
SRC=build/stems.cpp OUT=build/engine
mkdir -p build "$OUT"
[ -d "$SRC/.git" ] || git clone https://github.com/betweentwomidnights/stems.cpp.git "$SRC"
git -C "$SRC" checkout -q "$PIN"
[ "$(git -C "$SRC" rev-parse HEAD)" = "$PIN" ]
git -C "$SRC" submodule update --init --recursive ggml
FLAGS=(-DCMAKE_BUILD_TYPE=Release -DSTEMS_BUILD_TOOLS=OFF -DBUILD_TESTING=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF)
MINE=(-DCMAKE_BUILD_TYPE=Release)
case "$(uname -s)" in
  Darwin)
    MAC=(-DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 -DCMAKE_OSX_ARCHITECTURES="${ARCH:-$(uname -m)}")
    FLAGS+=(-DSTEMS_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON "${MAC[@]}"); MINE+=("${MAC[@]}") ;;
  # Each graphics driver as a file of its own: without a Vulkan driver the rest still works, on the processor.
  *) FLAGS+=(-DSTEMS_VULKAN=ON -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON) ;;
esac
JOBS="${JOBS:-4}"
cmake -S "$SRC" -B build/stems "${FLAGS[@]}"
cmake --build build/stems --config Release --parallel "$JOBS"
cmake -S engine -B build/split "${MINE[@]}"
cmake --build build/split --config Release --parallel "$JOBS"
./build/split/out/blend-test
(cd build && ./split/out/play-test)
find build/stems/bin \( -name '*.dll' -o -name '*.so*' -o -name '*.dylib' \) -exec cp -P {} "$OUT/" \;
if [ -f build/split/out/owo-split.exe ]; then cp build/split/out/owo-split.exe "$OUT/"; else cp build/split/out/owo-split "$OUT/"; fi
for f in build/split/out/owo-play.*; do case "$f" in *.dylib|*.so|*.dll) cp "$f" "$OUT/" ;; esac; done
ls -la "$OUT"
