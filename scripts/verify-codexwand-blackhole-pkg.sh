#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$ROOT/Resources/Info.plist")"
EXPECTED_RELEASE_TEAM_ID="${APPLE_TEAM_ID:-T486HD59BP}"
REQUIRE_DEVELOPER_ID=0
REQUIRE_NOTARIZED=0
POSITIONAL=()

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --require-developer-id) REQUIRE_DEVELOPER_ID=1 ;;
    --require-notarized)
      REQUIRE_NOTARIZED=1
      REQUIRE_DEVELOPER_ID=1
      ;;
    --*) print -u2 "unknown argument: $1"; exit 1 ;;
    *) POSITIONAL+=("$1") ;;
  esac
  shift
done

if [[ "${#POSITIONAL[@]}" -ne 2 ]]; then
  print -u2 "usage: $0 [--require-developer-id|--require-notarized] PACKAGE install|uninstall"
  exit 1
fi
PACKAGE="${POSITIONAL[1]}"
MODE="${POSITIONAL[2]}"
WORK_DIR="$(mktemp -d /private/tmp/codexwand-blackhole-package-verify.XXXXXX)"
EXPANDED="$WORK_DIR/expanded"
PAYLOAD_FILES="$WORK_DIR/payload-files"

cleanup() {
  case "$WORK_DIR" in
    /private/tmp/codexwand-blackhole-package-verify.*) rm -rf -- "$WORK_DIR" ;;
    *) print -u2 "refusing to clean unexpected verification path: $WORK_DIR" ;;
  esac
}
trap cleanup EXIT

test -f "$PACKAGE"
pkgutil --expand "$PACKAGE" "$EXPANDED"
test -f "$EXPANDED/PackageInfo"
if [[ -d "$EXPANDED/Scripts" ]] && \
   rg -n --pcre2 \
     '(?<![[:alnum:]_.-])(?:/usr/bin/)?(?:lipo|vtool|xcrun|xcode-select|xcodebuild|swift|swiftc|clang)(?![[:alnum:]_.-])' \
     "$EXPANDED/Scripts"; then
  print -u2 "package scripts must not require Xcode or Command Line Tools"
  exit 1
fi

case "$MODE" in
  install)
    grep -Fq 'identifier="com.jinsihou.CodexWand.installer"' "$EXPANDED/PackageInfo"
    grep -Fq '<payload ' "$EXPANDED/PackageInfo"
    pkgutil --payload-files "$PACKAGE" > "$PAYLOAD_FILES"
    grep -qx './Applications/Codex 魔杖.app/Contents/Info.plist' "$PAYLOAD_FILES"
    grep -qx './Applications/Codex 魔杖.app/Contents/MacOS/XiaomiRemoteBridgeMac' "$PAYLOAD_FILES"
    grep -qx './Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver/Contents/Info.plist' "$PAYLOAD_FILES"
    grep -qx './Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver/Contents/MacOS/CodexWandBlackHole2ch' "$PAYLOAD_FILES"
    test -x "$EXPANDED/Scripts/preinstall"
    test -x "$EXPANDED/Scripts/postinstall"
    grep -Fqx 'DRIVER_DESTINATION="${TARGET_VOLUME%/}/Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver"' "$EXPANDED/Scripts/preinstall"
    grep -Fqx 'APP_DESTINATION="${TARGET_VOLUME%/}/Applications/Codex 魔杖.app"' "$EXPANDED/Scripts/preinstall"
    grep -Fq '/usr/bin/pkill -x XiaomiRemoteBridgeMac 2>/dev/null || true' "$EXPANDED/Scripts/preinstall"
    grep -Fq '/bin/rm -rf -- "$APP_DESTINATION"' "$EXPANDED/Scripts/preinstall"
    grep -Fqx '/usr/bin/codesign --verify --deep --strict "$DRIVER_DESTINATION"' "$EXPANDED/Scripts/postinstall"
    grep -Fqx '/usr/bin/codesign --verify --deep --strict "$APP_DESTINATION"' "$EXPANDED/Scripts/postinstall"
    grep -Fqx '/usr/bin/killall coreaudiod' "$EXPANDED/Scripts/postinstall"
    grep -Fq '/bin/launchctl asuser "$CONSOLE_UID"' "$EXPANDED/Scripts/postinstall"
    ;;
  uninstall)
    grep -Fq 'identifier="com.jinsihou.CodexWandBlackHole2ch.uninstaller"' "$EXPANDED/PackageInfo"
    if grep -Fq '<payload ' "$EXPANDED/PackageInfo"; then
      print -u2 "uninstall package unexpectedly contains a payload declaration"
      exit 1
    fi
    test -x "$EXPANDED/Scripts/postinstall"
    grep -Fqx '/bin/rm -rf -- "$DESTINATION"' "$EXPANDED/Scripts/postinstall"
    grep -Fqx '/usr/bin/killall coreaudiod' "$EXPANDED/Scripts/postinstall"
    ;;
  *) print -u2 "unknown package mode: $MODE"; exit 1 ;;
esac

grep -Fq "version=\"$VERSION\"" "$EXPANDED/PackageInfo"
if [[ "$REQUIRE_DEVELOPER_ID" -eq 1 ]]; then
  SIGNATURE_DETAILS="$(pkgutil --check-signature "$PACKAGE" 2>&1)"
  rg -q 'Status: signed by a developer certificate issued by Apple for distribution' \
    <<<"$SIGNATURE_DETAILS"
  rg -q "Developer ID Installer: .*\\($EXPECTED_RELEASE_TEAM_ID\\)" \
    <<<"$SIGNATURE_DETAILS"
fi
if [[ "$REQUIRE_NOTARIZED" -eq 1 ]]; then
  xcrun stapler validate "$PACKAGE"
  GATEKEEPER_RESULT="$(spctl -a -vvv -t install "$PACKAGE" 2>&1)"
  rg -q '^source=Notarized Developer ID$' <<<"$GATEKEEPER_RESULT"
fi

print "CODEXWAND BLACKHOLE PACKAGE VERIFY PASS: $PACKAGE ($MODE)"
