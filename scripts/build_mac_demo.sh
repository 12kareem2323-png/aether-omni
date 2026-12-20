#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
build_dir="${AETHER_BUILD_DIR:-$HOME/Library/Caches/AetherOmni/mac-demo}"
mkdir -p "$build_dir"
build_dir="$(cd "$build_dir" && pwd -P)"
output="${1:-$build_dir/Aether Omni.app}"
if [[ -e "$output" ]]; then echo "Choose a new destination; $output already exists." >&2; exit 2; fi
case "$output" in /*) ;; *) output="$PWD/$output" ;; esac
parent="$(dirname "$output")"
mkdir -p "$parent"
staging="$(mktemp -d "${TMPDIR:-/tmp}/aether-build.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
sdk="${AETHER_MAC_SDK:-$(xcrun --show-sdk-path --sdk macosx)}"
# CLT 27.2 lacks the SwiftUI State macro plugin. The co-installed 26 SDK
# compiles the same macOS 15-view API using the traditional property wrapper.
if [[ -z "${AETHER_MAC_SDK:-}" && "$(xcode-select -p)" == */CommandLineTools && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
  sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
architecture="${AETHER_MAC_ARCH:-$(uname -m)}"
case "$architecture" in arm64) rust_arch=aarch64 ;; x86_64) rust_arch=x86_64 ;; *) echo "Unsupported Mac CPU: $architecture" >&2; exit 2 ;; esac
profile="${AETHER_CARGO_PROFILE:-release}"
case "$profile" in release) subdir=release ;; dev) subdir=debug ;; *) echo "Use release or dev profile" >&2; exit 2 ;; esac
# Do not bake the builder's home, vault path or repository location into panic messages.
# Encoded flags also support checkout paths that contain spaces.
if [[ -n "${RUSTFLAGS:-}" && -z "${CARGO_ENCODED_RUSTFLAGS:-}" ]]; then
  export CARGO_ENCODED_RUSTFLAGS="${RUSTFLAGS// /$'\x1f'}"
fi
for prefix in "$HOME=/builder" "${CARGO_HOME:-$HOME/.cargo}=/cargo" "$PWD=/aether"; do
  if [[ -n "${CARGO_ENCODED_RUSTFLAGS:-}" ]]; then CARGO_ENCODED_RUSTFLAGS+=$'\x1f'; fi
  export CARGO_ENCODED_RUSTFLAGS="${CARGO_ENCODED_RUSTFLAGS:-}--remap-path-prefix=$prefix"
done
cargo build --workspace --locked --profile "$profile" --features bindgen
target_dir="$(cargo metadata --format-version 1 --no-deps | python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')"
artifacts="$target_dir/$subdir"
native_artifacts="$artifacts"
if [[ "$architecture" != "$(uname -m)" ]]; then
  cargo build -p aether-core --lib --locked --profile "$profile" --target "$rust_arch-apple-darwin"
  artifacts="$target_dir/$rust_arch-apple-darwin/$subdir"
  build_dir="$build_dir/$architecture"
fi
bindings="$build_dir/bindings"
mkdir -p "$bindings"
"$native_artifacts/uniffi-bindgen" generate --language swift --no-format --out-dir "$bindings" "$native_artifacts/libaether_core.dylib"
bundle="$staging/Aether Omni.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Frameworks" "$bundle/Contents/Resources"
cp apps/apple/Demo/Resources/AetherOmni.icns "$bundle/Contents/Resources/"
cp docs/assets/aether-in-60-seconds.{mp4,vtt} "$bundle/Contents/Resources/"
cp "$artifacts/libaether_core.dylib" "$bundle/Contents/Frameworks/"
install_name_tool -id @rpath/libaether_core.dylib "$bundle/Contents/Frameworks/libaether_core.dylib"
codesign --force --sign - "$bundle/Contents/Frameworks/libaether_core.dylib"
ditto apps/apple/Demo/Resources/Obsidian "$bundle/Contents/Resources/Obsidian"
ditto docs/assets/studio "$bundle/Contents/Resources/studio"
# Optional local rebuild from a trusted copy of this app. Verify both the donor
# and the finished bundle. A local signature alone cannot identify a publisher.
if [[ -n "${AETHER_TRUSTED_LOCAL_BUILD:-}" ]]; then
  if [[ -n "${CI:-}" ]]; then echo 'CI must use the pinned assistant build.' >&2; exit 2; fi
  python3 scripts/verify_mac_release.py --arch "$architecture" "$AETHER_TRUSTED_LOCAL_BUILD"
  donor="$AETHER_TRUSTED_LOCAL_BUILD/Contents/Resources/LocalAssistant"
  ditto "$donor" "$bundle/Contents/Resources/LocalAssistant"
  diff -qr "$donor" "$bundle/Contents/Resources/LocalAssistant"
else
  python3 scripts/stage_mac_assistant.py "$bundle/Contents/Resources"
fi
scripts/build_velin_linked.sh "$bundle" "$build_dir/velin"
swiftc -swift-version 6 -parse-as-library -O -j "${AETHER_SWIFT_JOBS:-3}" -sdk "$sdk" -target "$architecture-apple-macos15.0" \
  -I "$build_dir/velin" -lVelinLinked -I "$bindings" -Xcc "-fmodule-map-file=$bindings/aether_coreFFI.modulemap" \
  -L "$bundle/Contents/Frameworks" -laether_core -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$bindings/aether_core.swift" apps/apple/Sources/AetherWorkspace/ImportDestination.swift \
  apps/apple/Sources/AetherWorkspace/ImageText.swift apps/apple/Demo/*.swift -o "$bundle/Contents/MacOS/AetherOmni"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Aether Omni</string>
<key>CFBundleIdentifier</key><string>local.aetheromni.notes</string>
<key>CFBundleExecutable</key><string>AetherOmni</string>
<key>CFBundleIconFile</key><string>AetherOmni</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.12.0</string>
<key>CFBundleVersion</key><string>41</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSMicrophoneUsageDescription</key><string>Use the microphone when you choose Dictate or Record microphone. Aether transcribes speech on this Mac.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Add the class actions you select to Apple Reminders.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xattr -cr "$bundle"
python3 scripts/verify_mac_release.py --finish --arch "$architecture" "$bundle"
case "$output" in
  *.zip) ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$output" ;;
  *) mv "$bundle" "$output"; codesign --verify --deep --strict "$output" ;;
esac
echo "$output"
