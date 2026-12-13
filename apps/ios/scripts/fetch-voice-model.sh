#!/usr/bin/env bash
# Downloads the on-device narration engine (sherpa-onnx + onnxruntime) and the Kokoro voice model
# into apps/ios/Vendor. Too large for git, so every checkout runs this once before building.
set -euo pipefail

IOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$IOS_DIR/Vendor"
CACHE="${MOONSTITCH_CACHE:-$HOME/Library/Caches/moonstitch-voice}"

SHERPA_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.4/sherpa-onnx-v1.13.4-ios.tar.bz2"
SHERPA_SHA256="596f33bff80046a52144745745fe54d55e8b23659d92209f5ab7d94c1259fe6d"
MODEL_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-en-v0_19.tar.bz2"
MODEL_SHA256="c9f0dd393615805b0bab050c340834d5e684e732aec91c0e860cd30e982c08bd"
MODEL_DIR="kokoro-int8-en-v0_19"

fetch() { # fetch <url> <sha256> -> prints cached path
  local url="$1" sha="$2" file="$CACHE/$(basename "$1")"
  mkdir -p "$CACHE"
  if [[ ! -f "$file" ]] || ! echo "$sha  $file" | shasum -a 256 -c - >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$file.part" "$url" >&2
    mv "$file.part" "$file"
  fi
  echo "$sha  $file" | shasum -a 256 -c - >&2 || { rm -f "$file"; echo "checksum mismatch: $url" >&2; exit 1; }
  echo "$file"
}

mkdir -p "$VENDOR"

if [[ ! -d "$VENDOR/sherpa-onnx.xcframework" || ! -d "$VENDOR/onnxruntime.xcframework" ]]; then
  archive="$(fetch "$SHERPA_URL" "$SHERPA_SHA256")"
  work="$(mktemp -d)"
  tar xjf "$archive" -C "$work"
  rm -rf "$VENDOR/sherpa-onnx.xcframework" "$VENDOR/onnxruntime.xcframework"
  mv "$work/build-ios/sherpa-onnx.xcframework" "$VENDOR/"
  cp -R "$work/build-ios/ios-onnxruntime/"*/onnxruntime.xcframework "$VENDOR/"
  rm -rf "$work"
fi

if [[ ! -f "$VENDOR/$MODEL_DIR/model.int8.onnx" ]]; then
  archive="$(fetch "$MODEL_URL" "$MODEL_SHA256")"
  rm -rf "${VENDOR:?}/$MODEL_DIR"
  tar xjf "$archive" -C "$VENDOR"
fi

echo "Voice engine ready in $VENDOR"
