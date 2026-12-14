#!/usr/bin/env bash
# Run from a checkout after scripts/build_mac_demo.sh. No microphone or real vault required.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/aether-checks.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
sdk="${AETHER_MAC_SDK:-$(xcrun --sdk macosx --show-sdk-path)}"
if [[ -z "${AETHER_MAC_SDK:-}" && "$(xcode-select -p)" == */CommandLineTools && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
  sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
with_models=true
if [[ "${1:-}" == "--no-models" ]]; then
  # CI uses the same Swift sources, generated SDK and native libraries. No
  # model downloads, access to a microphone, or release signing are needed.
  with_models=false
  build_dir="$scratch/build"
  app="$scratch/Checks.app"
  cargo build --workspace --locked --features bindgen
  artifacts="$(cargo metadata --format-version 1 --no-deps | python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')/debug"
  mkdir -p "$build_dir/bindings"
  "$artifacts/uniffi-bindgen" generate --no-format --language swift --out-dir "$build_dir/bindings" "$artifacts/libaether_core.dylib"
  scripts/build_velin_linked.sh "$app" "$build_dir/velin"
  lib="$app/Contents/Frameworks/libaether_core.dylib"
  cp "$artifacts/libaether_core.dylib" "$lib"
  install_name_tool -id @rpath/libaether_core.dylib "$lib"
  codesign --force --sign - "$lib"
else
  build_dir="${AETHER_BUILD_DIR:-$HOME/Library/Caches/AetherOmni/mac-demo}"
  app="${1:-$build_dir/Aether Omni.app}"
  if [[ ! -x "$app/Contents/Resources/LocalAssistant/runtime/whisper-cli" || ! -f "$build_dir/bindings/aether_core.swift" ]]; then
    echo "Build the native Mac app first and pass its .app path or use --no-models." >&2
    exit 2
  fi
  app="$(cd "$app" && pwd -P)"
fi
frameworks="$app/Contents/Frameworks"
models="$app/Contents/Resources/LocalAssistant"
bindings="$build_dir/bindings"
flags=(-swift-version 6 -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-macos15.0"
  -I "$build_dir/velin" -I "$bindings" -Xcc "-fmodule-map-file=$bindings/aether_coreFFI.modulemap"
  -L "$frameworks" -lVelinLinked -laether_core -Xlinker -rpath -Xlinker "$frameworks")
# Compile production sources as one shared test module. Every executable retains its own @main.
swiftc "${flags[@]}" -whole-module-optimization -Onone -enable-testing -emit-module -emit-library \
  -module-name AetherTestable -emit-module-path "$scratch/AetherTestable.swiftmodule" \
  "$bindings/aether_core.swift" apps/apple/Sources/AetherWorkspace/{ImportDestination,ImageText}.swift \
  apps/apple/Demo/*.swift -o "$scratch/libAetherTestable.dylib"
if "$with_models"; then
  say -v Samantha -o "$scratch/sample.aiff" "The class measured the temperature of the water at twenty degrees Celsius. The experiment used glass containers. Remember to prepare a graph by Friday."
  afconvert -f WAVE -d LEI16@16000 -c 1 "$scratch/sample.aiff" "$scratch/speech.wav"
fi
count=0
skipped=0
failures=0
for test in apps/apple/Demo/Tests/*Check.swift compatibility/obsidian/tests/*Check.swift compatibility/obsidian/tests/NativePortChecks.swift; do
  name="$(basename "$test" .swift)"
  if [[ -n "${AETHER_CHECK_PATTERN:-}" && ! "$name" =~ $AETHER_CHECK_PATTERN ]]; then continue; fi
  echo "Checking $name"
  { echo '@testable import AetherTestable'; cat "$test"; } >"$scratch/$name.swift"
  if ! swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lAetherTestable \
       -Xlinker -rpath -Xlinker "$scratch" "$scratch/$name.swift" -o "$scratch/$name"; then
    failures=$((failures+1))
    continue
  fi
  case "$name" in
    Lecture*|Voice*) set -- "$models" "$scratch/speech.wav" "$scratch/sample.aiff" ;;
    Assistant*|WritingSuggestion*|Semantic*|Claudian*|VaultCopilot*|ClassLink*|Tutor*) set -- "$models" ;;
    *) set -- ;;
  esac
  if ! "$with_models"; then
    case "$name" in
      Claudian*|VaultCopilot*)
        if [[ -n "${AETHER_TEST_MODEL_DIR:-}" ]]; then set -- "$AETHER_TEST_MODEL_DIR"; else set --; fi ;;
      WritingSuggestion*) set -- ;;
      Lecture*|Voice*|Assistant*|Semantic*|ClassLink*|Tutor*)
        echo "Compiled $name. Its runtime check requires packaged models."
        skipped=$((skipped+1))
        continue ;;
    esac
  fi
  if [[ "$name" == NativePortChecks && -n "${AETHER_PORT_IDS:-}" ]]; then
    read -r -a plugin_ids <<< "$AETHER_PORT_IDS"
    set -- "${plugin_ids[@]}"
  fi
  if "$scratch/$name" "$@"; then count=$((count+1)); else failures=$((failures+1)); fi
done
if [[ -z "${AETHER_CHECK_PATTERN:-}" || LinkedBoardCheck =~ $AETHER_CHECK_PATTERN ]]; then
  echo "Checking LinkedBoardCheck"
  velin=apps/apple/VelinBridge
  if swiftc -parse-as-library -target "$(uname -m)-apple-macos15.0" -swift-version 5 -sdk "$sdk" \
     -whole-module-optimization "$velin"/Upstream/*.swift "$velin"/LinkedBoard*.swift \
     "$velin"/Tests/LinkedBoardCheck.swift -o "$scratch/LinkedBoardCheck" && "$scratch/LinkedBoardCheck"; then
    count=$((count+1))
  else
    failures=$((failures+1))
  fi
fi
echo "Mac checks passed $count, failed $failures, runtime skipped $skipped"
[[ $failures -eq 0 && $count -gt 0 ]]
