#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
SOURCE="$ROOT/dist/CodexWandBlackHole2ch.driver"
DESTINATION="/Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver"
EXPECTED_BUNDLE_ID="com.jinsihou.CodexWandBlackHole2ch"

if [[ "${EUID}" -ne 0 ]]; then
  exec sudo "$0" "$@"
fi

test -d "$SOURCE"
"$ROOT/scripts/verify-codexwand-blackhole-driver.sh" --universal "$SOURCE"
if [[ -e "$DESTINATION" ]]; then
  PLIST="$DESTINATION/Contents/Info.plist"
  if [[ ! -f "$PLIST" ]] || \
     [[ "$(plutil -extract CFBundleIdentifier raw -o - "$PLIST" 2>/dev/null || true)" != "$EXPECTED_BUNDLE_ID" ]]; then
    print -u2 "Refusing to overwrite unrecognized driver: $DESTINATION"
    exit 2
  fi
  rm -rf -- "$DESTINATION"
fi

ditto --norsrc --noextattr --noqtn --noacl "$SOURCE" "$DESTINATION"
chown -R root:wheel "$DESTINATION"
find "$DESTINATION" -type d -exec chmod 755 {} \;
find "$DESTINATION" -type f -exec chmod 644 {} \;
chmod 755 "$DESTINATION/Contents/MacOS/CodexWandBlackHole2ch"
codesign --verify --deep --strict "$DESTINATION"

killall coreaudiod
print "Installed: $DESTINATION"
print "Open Codex 魔杖, refresh audio devices, then select CodexWand BlackHole 2ch."
