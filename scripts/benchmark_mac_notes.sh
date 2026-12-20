#!/usr/bin/env bash
# Build an isolated, optimised SwiftUI benchmark against an existing local Mac build.
# The subject is the checkout or an explicit local git commit. No live vault is opened.
set -euo pipefail
cd "$(dirname "$0")/.."
base="${AETHER_BUILD_DIR:-$HOME/Library/Caches/AetherOmni/mac-demo}"
app="${1:-$base/Aether Omni.app}"
sdk="${AETHER_MAC_SDK:-$(xcrun --sdk macosx --show-sdk-path)}"
if [[ -z "${AETHER_MAC_SDK:-}" && "$(xcode-select -p)" == */CommandLineTools && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
  sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
arch="$(uname -m)"
if [[ ! -d "$app/Contents/Frameworks" || ! -f "$base/bindings/aether_core.swift" ]]; then
  echo 'Build the Mac app first and supply its .app path and AETHER_BUILD_DIR.' >&2
  exit 2
fi
work="${AETHER_PROBE_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/aether-probe.XXXXXXXX")}"
mkdir -p "$work"
work="$(cd "$work" && pwd -P)"
lib="$app/Contents/Frameworks"
flags=(-swift-version 6 -parse-as-library -O -sdk "$sdk" -target "$arch-apple-macos15.0"
  -I "$base/velin" -I "$base/bindings" -Xcc "-fmodule-map-file=$base/bindings/aether_coreFFI.modulemap"
  -L "$lib" -lVelinLinked -laether_core -Xlinker -rpath -Xlinker "$lib")
echo "Probe directory: $work" >&2
# Build the Swift module and runner as a pair. Re-linking a cached Swift
# module with a different generation of the Rust bindings can crash UniFFI.
if [[ -e "$work/libAetherBenchSubject.dylib" || -e "$work/FrameProbe" ||
      -e "$work/NotebookWorkloads" || -e "$work/VaultWorkloads" || -e "$work/SearchWorkloads" ]]; then
  echo 'Use a fresh AETHER_PROBE_DIR, or run FrameProbe from the previous build directly.' >&2
  exit 2
fi
# An unbundled executable resolves resources beside the binary. Keep the
# design check local to this scratch directory and use the app’s exact bytes.
if [[ -d "$app/Contents/Resources/studio" ]]; then
  if [[ -e "$work/studio" ]]; then echo "Use a fresh probe directory." >&2; exit 2; fi
  ditto "$app/Contents/Resources/studio" "$work/studio"
fi
src="$(mktemp -d "$work/subject.XXXXXXXX")"
if [[ -n "${AETHER_PROBE_COMMIT:-}" ]]; then
  git archive "$(git rev-parse --verify "$AETHER_PROBE_COMMIT^{commit}")" apps/apple/Demo apps/apple/Sources/AetherWorkspace | tar -xf - -C "$src"
else
  mkdir -p "$src/apps/apple/"{Demo,Sources/AetherWorkspace}
  cp apps/apple/Demo/*.swift "$src/apps/apple/Demo/"
  cp apps/apple/Sources/AetherWorkspace/{ImportDestination,ImageText}.swift "$src/apps/apple/Sources/AetherWorkspace/"
fi
# Only make the container visible to the harness in the isolated copy.
sed -i '' 's/^private struct NotesWorkspace: View/struct NotesWorkspace: View/' "$src/apps/apple/Demo/ImportDemo.swift"
swiftc "${flags[@]}" -j "${AETHER_SWIFT_JOBS:-4}" -enable-testing -emit-library -emit-module -module-name AetherBenchSubject \
  -emit-module-path "$work/AetherBenchSubject.swiftmodule" "$base/bindings/aether_core.swift" \
  "$src"/apps/apple/Sources/AetherWorkspace/{ImportDestination,ImageText}.swift \
  "$src"/apps/apple/Demo/*.swift -o "$work/libAetherBenchSubject.dylib"
if [[ -n "${AETHER_PROBE_COMMIT:-}" ]]; then flags+=(-D LEGACY_PROBE); fi
checks=(FrameProbe)
if [[ "${AETHER_PROBE_WORKLOADS:-0}" == 1 ]]; then
  checks+=(NotebookWorkloads VaultWorkloads SearchWorkloads LineTiming)
fi
for check in "${checks[@]}"; do
  swiftc "${flags[@]}" -I "$work" -L "$work" -lAetherBenchSubject -Xlinker -rpath -Xlinker "$work" \
    "tests/mac/$check.swift" -o "$work/$check"
done
if [[ "${AETHER_PROBE_BUILD_ONLY:-0}" != 1 ]]; then
  for check in "${checks[@]}"; do "$work/$check"; done
fi
