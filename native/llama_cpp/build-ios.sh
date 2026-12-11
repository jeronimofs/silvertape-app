#!/usr/bin/env bash
# Builds libsilvertape_llm.a for iOS devices (arm64): llama.cpp + ggml (Metal) + the
# C wrapper in silvertape_llm.cpp, merged into one static library. The Runner target
# links it with -force_load, so Dart's DynamicLibrary.process() can find st_llm_*.
#
# Output: ios/Frameworks/libsilvertape_llm.a (generated; not versioned in git).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC="$ROOT/native/llama_cpp"
LLAMA="$SRC/llama.cpp"
BUILD="$ROOT/native/build/ios-arm64"
OUT_DIR="$ROOT/ios/Frameworks"
DEPLOY_TARGET="${IOS_DEPLOYMENT_TARGET:-15.0}"

if [ ! -f "$LLAMA/CMakeLists.txt" ]; then
  echo "llama.cpp not found at $LLAMA" >&2
  exit 1
fi

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
CC="$(xcrun --sdk iphoneos -f clang)"
CXX="$(xcrun --sdk iphoneos -f clang++)"

cmake -S "$LLAMA" -B "$BUILD" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT="$SDK_PATH" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOY_TARGET" \
  -DCMAKE_C_COMPILER="$CC" \
  -DCMAKE_CXX_COMPILER="$CXX" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_CURL=OFF \
  -DGGML_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DGGML_OPENMP=OFF \
  -DGGML_BLAS=OFF

cmake --build "$BUILD" --target llama --config Release -j "$(sysctl -n hw.ncpu)"

# The wrapper is compiled here (not via add_library SHARED in CMakeLists.txt, which
# would produce a dylib that an iOS app cannot ship).
"$CXX" -std=c++17 -O2 -fPIC -arch arm64 \
  -isysroot "$SDK_PATH" -miphoneos-version-min="$DEPLOY_TARGET" \
  -I"$LLAMA/include" -I"$LLAMA/ggml/include" \
  -c "$SRC/silvertape_llm.cpp" -o "$BUILD/silvertape_llm.o"

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR/libsilvertape_llm.a"
# Merge every static archive produced by the llama build with the wrapper object.
find "$BUILD" -name '*.a' -print0 | xargs -0 libtool -static -o "$OUT_DIR/libsilvertape_llm.a" "$BUILD/silvertape_llm.o"

echo "Built $OUT_DIR/libsilvertape_llm.a"
