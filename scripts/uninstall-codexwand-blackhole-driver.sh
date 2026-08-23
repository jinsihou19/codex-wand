#!/bin/zsh
set -euo pipefail

DESTINATION="/Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver"
EXPECTED_BUNDLE_ID="com.jinsihou.CodexWandBlackHole2ch"

if [[ "${EUID}" -ne 0 ]]; then
  exec sudo "$0" "$@"
fi

if [[ ! -e "$DESTINATION" ]]; then
  print "Driver is not installed: $DESTINATION"
  exit 0
fi
PLIST="$DESTINATION/Contents/Info.plist"
test -f "$PLIST"
test "$(plutil -extract CFBundleIdentifier raw -o - "$PLIST")" = "$EXPECTED_BUNDLE_ID"

rm -rf -- "$DESTINATION"
killall coreaudiod
print "Removed: $DESTINATION"
