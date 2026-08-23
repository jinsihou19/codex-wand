#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
EXPECTED_DEPLOYMENT_TARGET="${CODEX_WAND_MACOS_DEPLOYMENT_TARGET:-12.0}"
EXPECTED_RELEASE_TEAM_ID="${APPLE_TEAM_ID:-T486HD59BP}"
DRIVER="$ROOT/dist/CodexWandBlackHole2ch.driver"
REQUIRE_DEVELOPER_ID=0
UNIVERSAL=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --require-developer-id) REQUIRE_DEVELOPER_ID=1 ;;
    --universal) UNIVERSAL=1 ;;
    --*) print -u2 "unknown argument: $1"; exit 1 ;;
    *) DRIVER="$1" ;;
  esac
  shift
done

PLIST="$DRIVER/Contents/Info.plist"
BINARY="$DRIVER/Contents/MacOS/CodexWandBlackHole2ch"

test -d "$DRIVER"
test -f "$PLIST"
test -x "$BINARY"
test "$(plutil -extract CFBundleIdentifier raw -o - "$PLIST")" = \
  "com.jinsihou.CodexWandBlackHole2ch"
test "$(plutil -extract CFBundleName raw -o - "$PLIST")" = \
  "CodexWandBlackHole2ch"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$PLIST")" = "0.7.1"
test "$(plutil -extract 'CFPlugInFactories.8580B48E-B538-4BE6-9CD2-FB681C695D81' raw -o - "$PLIST")" = \
  "BlackHole_Create"
codesign --verify --deep --strict "$DRIVER"

if [[ "$REQUIRE_DEVELOPER_ID" -eq 1 ]]; then
  SIGNATURE_DETAILS="$(codesign -dvvv "$DRIVER" 2>&1)"
  rg -q '^Authority=Developer ID Application:' <<<"$SIGNATURE_DETAILS"
  rg -q '^CodeDirectory .*flags=.*runtime' <<<"$SIGNATURE_DETAILS"
  rg -q '^Timestamp=' <<<"$SIGNATURE_DETAILS"
  test "$(print -r -- "$SIGNATURE_DETAILS" | sed -n 's/^TeamIdentifier=//p' | head -n 1)" = \
    "$EXPECTED_RELEASE_TEAM_ID"
fi

ARCHS="$(lipo -archs "$BINARY")"
if [[ "$UNIVERSAL" -eq 1 ]]; then
  for required in arm64 x86_64; do
    print -r -- "$ARCHS" | tr ' ' '\n' | rg -qx "$required"
  done
fi
for arch in $(lipo -archs "$BINARY"); do
  xcrun vtool -show-build -arch "$arch" "$BINARY" | \
    rg -q "^    minos ${EXPECTED_DEPLOYMENT_TARGET//./\\.}$"
done
strings "$BINARY" | rg -qx 'CodexWand BlackHole %ich'
strings "$BINARY" | rg -qx 'CodexWand BlackHole%ich_UID'

print "CODEXWAND BLACKHOLE DRIVER VERIFY PASS: $DRIVER"
