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
host="$(uname -m)"
architecture="$host"
with_models=true
if [[ "${1:-}" == "--no-models" ]]; then
  # CI uses the same Swift sources, generated SDK and native libraries. No
  # model downloads, access to a microphone, or release signing are needed.
  with_models=false
  # Cargo and the generated test bundle must target the same host in this mode.
  export AETHER_MAC_ARCH="$host"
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
  if [[ ! -x "$app/Contents/MacOS/AetherOmni" || ! -x "$app/Contents/Resources/LocalAssistant/runtime/whisper-cli" ]]; then
    echo "Build the native Mac app first and pass its .app path or use --no-models." >&2
    exit 2
  fi
  app="$(cd "$app" && pwd -P)"
  # Keep Swift and the SDK tools native. Only the test executables and bundled
  # workers run under Rosetta when checking the Intel release on Apple silicon.
  architecture="$(lipo -archs "$app/Contents/MacOS/AetherOmni")"
  case "$host:$architecture" in
    arm64:arm64|x86_64:x86_64) ;;
    arm64:x86_64)
      if ! /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
        echo "Testing an Intel bundle on Apple silicon requires Rosetta." >&2
        exit 2
      fi
      build_dir="$build_dir/$architecture"
      ;;
    *) echo "Cannot run a $architecture Mac bundle on $host." >&2; exit 2 ;;
  esac
  if [[ ! -f "$build_dir/bindings/aether_core.swift" || ! -f "$build_dir/velin/VelinLinked.swiftmodule" ]]; then
    echo "Missing $architecture bindings in $build_dir. Build with AETHER_MAC_ARCH=$architecture first." >&2
    exit 2
  fi
fi
echo "Mac checks target $architecture on $host."
frameworks="$app/Contents/Frameworks"
models="$app/Contents/Resources/LocalAssistant"
bindings="$build_dir/bindings"
flags=(-swift-version 6 -parse-as-library -sdk "$sdk" -target "$architecture-apple-macos15.0"
  -I "$build_dir/velin" -I "$bindings" -Xcc "-fmodule-map-file=$bindings/aether_coreFFI.modulemap"
  -L "$frameworks" -lVelinLinked -laether_core -Xlinker -rpath -Xlinker "$frameworks")
# Reuse the same Swift sources for optional, isolated accuracy trials.
# The caller supplies a NEW directory outside the checkout. No test vault,
# recordings or models are copied into it.
module_dir="$scratch"
if [[ -n "${AETHER_TRIAL_TOOLS_DIR:-}" ]]; then
  if [[ "$AETHER_TRIAL_TOOLS_DIR" != /* ]] || ! mkdir "$AETHER_TRIAL_TOOLS_DIR"; then
    echo "Choose a new absolute directory for AETHER_TRIAL_TOOLS_DIR." >&2
    exit 2
  fi
  module_dir="$(cd "$AETHER_TRIAL_TOOLS_DIR" && pwd -P)"
fi
# Compile production sources as one shared test module. Every executable retains its own @main.
swiftc "${flags[@]}" -whole-module-optimization -Onone -enable-testing -emit-module -emit-library \
  -module-name AetherTestable -emit-module-path "$module_dir/AetherTestable.swiftmodule" \
  "$bindings/aether_core.swift" apps/apple/Sources/AetherWorkspace/{ImportDestination,ImageText}.swift \
  apps/apple/Demo/*.swift -o "$module_dir/libAetherTestable.dylib"
# Give PencilKit a bundle identifier for its replica preferences even when
# these checks run as standalone executables outside the .app wrapper.
pencil_identity() {
  local info="$scratch/$1-Info.plist"
  cat >"$info" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.aetheromni.checks.$1</string>
<key>CFBundleName</key><string>$1</string>
<key>CFBundleExecutable</key><string>$1</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
  identity=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$info")
}
compile_check() {
  local -a identity=()
  case "${2##*/}" in
    MobileSketchCheck|MobilePackage) pencil_identity "${2##*/}" ;;
  esac
  swiftc "${flags[@]}" -I "$module_dir" -L "$module_dir" -lAetherTestable \
    -Xlinker -rpath -Xlinker "$module_dir" ${identity[@]+"${identity[@]}"} "$1" -o "$2"
}
if [[ -n "${AETHER_TRIAL_TOOLS_DIR:-}" ]]; then
  for trial in Documents StudyTrial MobilePackage; do
    { echo '@testable import AetherTestable'; cat "tests/trials/$trial.swift"; } >"$scratch/$trial.swift"
    compile_check "$scratch/$trial.swift" "$module_dir/$trial"
  done
fi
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
  if ! compile_check "$scratch/$name.swift" "$scratch/$name"; then
    failures=$((failures+1))
    continue
  fi
  case "$name" in
    ChatGPTNoteCheck) set -- "$(xcrun --find python3)" ;;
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
  pencil_identity LinkedBoardCheck
  if swiftc -parse-as-library -target "$architecture-apple-macos15.0" -swift-version 5 -sdk "$sdk" \
     -whole-module-optimization "$velin"/Upstream/*.swift "$velin"/LinkedBoard*.swift \
     "${identity[@]}" "$velin"/Tests/LinkedBoardCheck.swift -o "$scratch/LinkedBoardCheck" && "$scratch/LinkedBoardCheck"; then
    count=$((count+1))
  else
    failures=$((failures+1))
  fi
fi
echo "Mac checks passed $count, failed $failures, runtime skipped $skipped"
[[ $failures -eq 0 && $count -gt 0 ]]
