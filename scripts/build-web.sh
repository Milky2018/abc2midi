#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

moon build --target wasm-gc --release
cp _build/wasm-gc/release/build/cmd/wasm/wasm.wasm web/abc2midi.wasm
ls -lh web/abc2midi.wasm
