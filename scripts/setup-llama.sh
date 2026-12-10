#!/usr/bin/env bash
set -euo pipefail

# Pinned llama.cpp release tag (MIT)
LLAMA_TAG="b4856"
TARGET_DIR="$(cd "$(dirname "$0")/.." && pwd)/native/llama_cpp/llama.cpp"

if [ -d "$TARGET_DIR/.git" ]; then
  echo "llama.cpp already present at $TARGET_DIR"
  exit 0
fi

git clone --depth 1 --branch "$LLAMA_TAG" https://github.com/ggml-org/llama.cpp.git "$TARGET_DIR"
echo "Fetched llama.cpp ($LLAMA_TAG) into $TARGET_DIR"
