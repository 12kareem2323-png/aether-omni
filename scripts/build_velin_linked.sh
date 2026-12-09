#!/usr/bin/env bash
set -euo pipefail
bundle="${1:?expected the Aether app bundle}"; build="${2:?expected a build directory}"
cd "$(dirname "$0")/.."
src=apps/apple/VelinBridge
helper="$bundle/Contents/Helpers/Velin Linked Boards.app"
frameworks="$bundle/Contents/Frameworks"
mkdir -p "$frameworks" "$bundle/Contents/Resources" "$helper/Contents/MacOS" "$build"
sdk="${AETHER_MAC_SDK:-$(xcrun --show-sdk-path --sdk macosx)}"
if [[ -z "${AETHER_MAC_SDK:-}" && "$(xcode-select -p)" == */CommandLineTools && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
  sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
args=(-sdk "$sdk" -target "${AETHER_MAC_ARCH:-$(uname -m)}-apple-macos15.0" -swift-version 5 -O -parse-as-library)
# The companion and the inline editor both load this exact library.
swiftc "${args[@]}" -whole-module-optimization -emit-library -emit-module -module-name VelinLinked \
  -emit-module-path "$build/VelinLinked.swiftmodule" -Xlinker -install_name -Xlinker @rpath/libVelinLinked.dylib \
  "$src"/Upstream/*.swift "$src"/LinkedBoard*.swift -o "$frameworks/libVelinLinked.dylib"
codesign --force --sign - "$frameworks/libVelinLinked.dylib"
swiftc "${args[@]}" -I "$build" -L "$frameworks" -lVelinLinked \
  -Xlinker -rpath -Xlinker @executable_path/../../../../Frameworks \
  "$src/Companion.swift" -o "$helper/Contents/MacOS/VelinLinkedBoards"
cp "$src/Companion-Info.plist" "$helper/Contents/Info.plist"
cp "$src/Upstream/LICENSE" "$bundle/Contents/Resources/Velin-LICENSE.txt"
codesign --force --sign - "$helper"
