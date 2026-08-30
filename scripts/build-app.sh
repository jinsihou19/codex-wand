#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
CONFIGURATION="${CONFIGURATION:-release}"
DEPLOYMENT_TARGET="${CODEX_WAND_MACOS_DEPLOYMENT_TARGET:-12.0}"
APP_NAME="XiaomiRemoteBridgeMac"
DISPLAY_NAME="Codex 魔杖"
OUTPUT_DIR="$ROOT/dist"
APP_DIR="$OUTPUT_DIR/$DISPLAY_NAME.app"
ENTITLEMENTS="$ROOT/Resources/XiaomiRemoteBridgeMac.entitlements"
EXPECTED_RELEASE_TEAM_ID="${APPLE_TEAM_ID:-T486HD59BP}"
LOCAL_SIGNING_IDENTITY="${CODEX_WAND_CODESIGN_IDENTITY:-}"

if [[ ! "$DEPLOYMENT_TARGET" =~ '^[0-9]+\.[0-9]+$' ]]; then
  print -u2 "CODEX_WAND_MACOS_DEPLOYMENT_TARGET must be a major.minor version"
  exit 1
fi

UNIVERSAL=0
RELEASE_SIGN=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --release-sign) RELEASE_SIGN=1 ;;
    *) print -u2 "unknown argument: $arg"; exit 1 ;;
  esac
done

cd "$ROOT"
test -f "$ENTITLEMENTS"

AVAILABLE_SIGNING_IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null)"
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  if [[ -z "${CODEX_WAND_CODESIGN_IDENTITY:-}" ]]; then
    print -u2 "CODEX_WAND_CODESIGN_IDENTITY must name a Developer ID Application identity for --release-sign"
    exit 1
  fi
  if [[ "$LOCAL_SIGNING_IDENTITY" != "Developer ID Application:"* ]]; then
    print -u2 "--release-sign requires a Developer ID Application identity"
    exit 1
  fi
  if ! rg -Fq "\"$LOCAL_SIGNING_IDENTITY\"" <<<"$AVAILABLE_SIGNING_IDENTITIES"; then
    print -u2 "Developer ID signing identity is not available in the current keychain"
    exit 1
  fi
else
  LOCAL_SIGNING_IDENTITY="${LOCAL_SIGNING_IDENTITY:-$(
    sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' \
      <<<"$AVAILABLE_SIGNING_IDENTITIES" | head -n 1
  )}"
  if [[ -z "$LOCAL_SIGNING_IDENTITY" ]] || \
     ! rg -Fq "\"$LOCAL_SIGNING_IDENTITY\"" <<<"$AVAILABLE_SIGNING_IDENTITIES"; then
    LOCAL_SIGNING_IDENTITY="-"
  fi
fi

if [[ "$UNIVERSAL" -eq 1 ]]; then
  ARM64_SCRATCH="$ROOT/.build/arm64-$CONFIGURATION"
  X86_64_SCRATCH="$ROOT/.build/x86_64-$CONFIGURATION"
  xcrun swift build -c "$CONFIGURATION" \
    --scratch-path "$ARM64_SCRATCH" \
    --triple "arm64-apple-macosx$DEPLOYMENT_TARGET"
  ARM64_BIN_DIR="$(xcrun swift build -c "$CONFIGURATION" \
    --scratch-path "$ARM64_SCRATCH" \
    --triple "arm64-apple-macosx$DEPLOYMENT_TARGET" \
    --show-bin-path)"
  xcrun swift build -c "$CONFIGURATION" \
    --scratch-path "$X86_64_SCRATCH" \
    --triple "x86_64-apple-macosx$DEPLOYMENT_TARGET"
  X86_64_BIN_DIR="$(xcrun swift build -c "$CONFIGURATION" \
    --scratch-path "$X86_64_SCRATCH" \
    --triple "x86_64-apple-macosx$DEPLOYMENT_TARGET" \
    --show-bin-path)"

  UNIVERSAL_BIN="$ROOT/.build/universal-$CONFIGURATION/$APP_NAME"
  mkdir -p "${UNIVERSAL_BIN:h}"
  lipo -create -output "$UNIVERSAL_BIN" \
    "$ARM64_BIN_DIR/$APP_NAME" \
    "$X86_64_BIN_DIR/$APP_NAME"
  BIN_PATH="$UNIVERSAL_BIN"
  FRAMEWORK_SOURCE="$ARM64_BIN_DIR/Sparkle.framework"
else
  xcrun swift build -c "$CONFIGURATION"
  BIN_DIR="$(xcrun swift build -c "$CONFIGURATION" --show-bin-path)"
  BIN_PATH="$BIN_DIR/$APP_NAME"
  FRAMEWORK_SOURCE="$BIN_DIR/Sparkle.framework"
fi

test -d "$FRAMEWORK_SOURCE"

case "$APP_DIR" in
  "$ROOT/dist/"*.app) ;;
  *) print -u2 "refusing to clean unexpected app path: $APP_DIR"; exit 1 ;;
esac
rm -rf -- "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"
ditto --norsrc --noextattr --noqtn --noacl \
  "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
strip -S -x "$APP_DIR/Contents/MacOS/$APP_NAME"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
plutil -replace LSMinimumSystemVersion -string "$DEPLOYMENT_TARGET" \
  "$APP_DIR/Contents/Info.plist"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/LICENSE" "$APP_DIR/Contents/Resources/LICENSE"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/README.md" "$APP_DIR/Contents/Resources/README.md"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/THIRD_PARTY_NOTICES.md" "$APP_DIR/Contents/Resources/THIRD_PARTY_NOTICES.md"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/Sparkle-LICENSE.txt" "$APP_DIR/Contents/Resources/Sparkle-LICENSE.txt"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/豆包输入法兼容说明.txt" \
  "$APP_DIR/Contents/Resources/豆包输入法兼容说明.txt"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/COPYRIGHT" "$APP_DIR/Contents/Resources/COPYRIGHT"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/UPSTREAM.md" "$APP_DIR/Contents/Resources/UPSTREAM.md"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/RC003-remote-photo.png" \
  "$APP_DIR/Contents/Resources/RC003-remote-photo.png"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/ARN9-remote-photo.png" \
  "$APP_DIR/Contents/Resources/ARN9-remote-photo.png"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/Resources/CodexWand.icns" \
  "$APP_DIR/Contents/Resources/CodexWand.icns"
for status_icon in \
  StatusIconTemplate.png \
  StatusIconTemplate@2x.png \
  StatusIconActiveTemplate.png \
  StatusIconActiveTemplate@2x.png; do
  ditto --norsrc --noextattr --noqtn --noacl \
    "$ROOT/Resources/$status_icon" \
    "$APP_DIR/Contents/Resources/$status_icon"
done
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/device-profiles" \
  "$APP_DIR/Contents/Resources/device-profiles"
ditto --norsrc --noextattr --noqtn --noacl \
  "$FRAMEWORK_SOURCE" \
  "$APP_DIR/Contents/Frameworks/Sparkle.framework"

SPARKLE_FRAMEWORK="$APP_DIR/Contents/Frameworks/Sparkle.framework"
SPARKLE_VERSION_DIR="$SPARKLE_FRAMEWORK/Versions/B"
test -d "$SPARKLE_VERSION_DIR/XPCServices/Installer.xpc"
test -d "$SPARKLE_VERSION_DIR/XPCServices/Downloader.xpc"
test -x "$SPARKLE_VERSION_DIR/Autoupdate"
test -d "$SPARKLE_VERSION_DIR/Updater.app"

HARDENED_RUNTIME=0
if [[ "$RELEASE_SIGN" -eq 1 || "$LOCAL_SIGNING_IDENTITY" != "-" ]]; then
  HARDENED_RUNTIME=1
fi

sign_sparkle_components() {
  local identity="$1"
  shift
  local common_args=(--force)
  if [[ "$HARDENED_RUNTIME" -eq 1 ]]; then
    common_args+=(--options runtime)
  fi
  common_args+=(--sign "$identity" "$@")

  codesign "${common_args[@]}" \
    "$SPARKLE_VERSION_DIR/XPCServices/Installer.xpc"
  codesign "${common_args[@]}" --preserve-metadata=entitlements \
    "$SPARKLE_VERSION_DIR/XPCServices/Downloader.xpc"
  codesign "${common_args[@]}" "$SPARKLE_VERSION_DIR/Autoupdate"
  codesign "${common_args[@]}" "$SPARKLE_VERSION_DIR/Updater.app"
  codesign "${common_args[@]}" "$SPARKLE_FRAMEWORK"
}

if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  print "codesign identity: Developer ID Application (release)"
  sign_sparkle_components "$LOCAL_SIGNING_IDENTITY" --timestamp
  codesign \
    --force \
    --entitlements "$ENTITLEMENTS" \
    --options runtime \
    --timestamp \
    --sign "$LOCAL_SIGNING_IDENTITY" \
    "$APP_DIR"
elif [[ "$LOCAL_SIGNING_IDENTITY" = "-" ]]; then
  print "codesign identity: ad-hoc"
  sign_sparkle_components - --timestamp=none
  codesign \
    --force \
    --entitlements "$ENTITLEMENTS" \
    --sign - \
    --timestamp=none \
    "$APP_DIR"
else
  print "codesign identity: $LOCAL_SIGNING_IDENTITY"
  sign_sparkle_components "$LOCAL_SIGNING_IDENTITY"
  codesign \
    --force \
    --entitlements "$ENTITLEMENTS" \
    --options runtime \
    --sign "$LOCAL_SIGNING_IDENTITY" \
    "$APP_DIR"
fi
codesign --verify --deep --strict "$APP_DIR"

EXPECTED_ENTITLEMENTS="$(plutil -convert xml1 -o - "$ENTITLEMENTS")"
SIGNED_ENTITLEMENTS="$(codesign -d --entitlements :- "$APP_DIR" 2>/dev/null)"
NORMALIZED_SIGNED_ENTITLEMENTS="$(plutil -convert xml1 -o - - <<<"$SIGNED_ENTITLEMENTS")"
if [[ "$NORMALIZED_SIGNED_ENTITLEMENTS" != "$EXPECTED_ENTITLEMENTS" ]]; then
  print -u2 "app signature entitlements differ from the reviewed entitlement allowlist"
  exit 1
fi

if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  SIGNATURE_DETAILS="$(codesign -dv --verbose=4 "$APP_DIR" 2>&1)"
  if ! rg -q '^Authority=Developer ID Application:' <<<"$SIGNATURE_DETAILS"; then
    print -u2 "release signature is not a Developer ID Application signature"
    exit 1
  fi
  if ! rg -q '^CodeDirectory .*flags=.*\(runtime\)' <<<"$SIGNATURE_DETAILS"; then
    print -u2 "release signature is missing the hardened runtime flag"
    exit 1
  fi
  if ! rg -q '^Timestamp=' <<<"$SIGNATURE_DETAILS"; then
    print -u2 "release signature is missing a secure timestamp"
    exit 1
  fi
  if [[ "$(print -r -- "$SIGNATURE_DETAILS" | sed -n 's/^TeamIdentifier=//p' | head -n 1)" != "$EXPECTED_RELEASE_TEAM_ID" ]]; then
    print -u2 "release signature TeamIdentifier is not the reviewed project team"
    exit 1
  fi
  DESIGNATED_REQUIREMENT="$(codesign -dr - "$APP_DIR" 2>&1)"
  if ! rg -Fq "certificate leaf[subject.OU] = $EXPECTED_RELEASE_TEAM_ID" <<<"$DESIGNATED_REQUIREMENT"; then
    print -u2 "release signature designated requirement is not pinned to the reviewed project team"
    exit 1
  fi
fi

print "$APP_DIR"
