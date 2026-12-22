#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

moon build --target wasm-gc --release
RAW_WASM="_build/wasm-gc/release/build/cmd/wasm/wasm.wasm"

WASM_OPT_FLAGS=(
  -Oz
  --enable-gc
  --enable-reference-types
  --enable-bulk-memory
  --enable-bulk-memory-opt
  --enable-sign-ext
  --enable-nontrapping-float-to-int
  --enable-multivalue
  --enable-mutable-globals
  --enable-tail-call
)

if command -v wasm-opt >/dev/null 2>&1; then
  wasm-opt "${WASM_OPT_FLAGS[@]}" "$RAW_WASM" -o web/abc2midi.wasm
elif command -v npx >/dev/null 2>&1; then
  TMP_NPX_CACHE="$(mktemp -d "${TMPDIR:-/tmp}/wasmopt-cache.XXXXXX")"
  trap 'rm -rf "$TMP_NPX_CACHE"' EXIT
  npx --cache "$TMP_NPX_CACHE" --yes --package binaryen wasm-opt "${WASM_OPT_FLAGS[@]}" "$RAW_WASM" -o web/abc2midi.wasm
else
  cp "$RAW_WASM" web/abc2midi.wasm
fi

ls -lh web/abc2midi.wasm
