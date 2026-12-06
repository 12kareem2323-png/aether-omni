#!/usr/bin/env bash
# Run from any directory. Use --no-models for CI or a source-only setup.
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$project_dir"
include_models=true
models_only=false
case "${1:-}" in
  "") ;;
  --no-models) include_models=false ;;
  --models-only) models_only=true ;;
  --help) echo "Usage: scripts/bootstrap_dev.sh [--no-models | --models-only]"; exit 0 ;;
  *) echo "Unknown option: $1" >&2; exit 2 ;;
esac
if [[ $# -gt 1 ]]; then echo "Expected at most one option" >&2; exit 2; fi
fetch() { curl --fail --location --silent --show-error --retry 3 --connect-timeout 20 --proto '=https' --proto-redir '=https' "$@"; }
if ! "$models_only"; then
  export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
  if ! command -v rustup >/dev/null; then
    installer="$(mktemp)"
    trap 'rm -f "$installer"' EXIT
    fetch https://sh.rustup.rs -o "$installer"
    sh "$installer" -y --no-modify-path --profile minimal --default-toolchain stable
    rm -f "$installer"
    trap - EXIT
  fi
  rustup toolchain install stable --profile minimal --component rustfmt --component clippy
  # The generated tool and core must use the exact same UniFFI metadata ABI.
  cargo +stable install --locked --path core/aether-core --bin uniffi-bindgen --features bindgen
  cargo +stable build --workspace --locked
  # sqlite-vec is compiled into the core. Verify a real vec0 connection.
  cargo +stable test --locked -p aether-core --test import_flow vector_extension_loads
fi
if "$include_models"; then
  : "${AETHER_MODEL_DIR:=$project_dir/.local/models}"
  mkdir -p "$AETHER_MODEL_DIR"
  model_dir="$(cd "$AETHER_MODEL_DIR" && pwd -P)"
  digest() {
    if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
  }
  download_model() (
    set -euo pipefail
    local name="$1" hash="$2" url="$3" dest temp
    dest="$model_dir/$name"
    if [[ -e "$dest" ]]; then
      if [[ "$(digest "$dest")" == "$hash" ]]; then echo "Verified $name"; exit 0; fi
      echo "Existing $dest differs from the approved digest. Move it aside before retrying." >&2
      exit 1
    fi
    temp="$(mktemp "$model_dir/.download.XXXXXXXX")"
    trap 'rm -f "$temp"' EXIT
    echo "Downloading $name"
    fetch "$url" -o "$temp"
    if [[ "$(digest "$temp")" != "$hash" ]]; then echo "Checksum mismatch for $name" >&2; exit 1; fi
    # Atomic no-clobber publication on the same volume, including concurrent setup runs.
    ln "$temp" "$dest" || [[ -f "$dest" && "$(digest "$dest")" == "$hash" ]]
    echo "Verified $name"
  )
  download_model ggml-large-v3-turbo-q5_0.bin 394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2 \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q5_0.bin
  download_model qwen2.5-1.5b-instruct-q4_k_m.gguf 6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e \
    https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/91cad51170dc346986eccefdc2dd33a9da36ead9/qwen2.5-1.5b-instruct-q4_k_m.gguf
fi
