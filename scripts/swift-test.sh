#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
SPARKLE_FRAMEWORK="$ROOT/Vendor/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"

cd "$ROOT"
xcrun swift build --build-tests
BIN_DIR="$(xcrun swift build --show-bin-path)"
mkdir -p "$BIN_DIR/PackageFrameworks"
ditto --norsrc --noextattr --noqtn --noacl \
  "$SPARKLE_FRAMEWORK" \
  "$BIN_DIR/PackageFrameworks/Sparkle.framework"
xcrun swift test --skip-build
