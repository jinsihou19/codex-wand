#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
BLACKHOLE_TAG="v0.7.1"
BLACKHOLE_COMMIT="e2b22aaaba4e507a097131704bf96dabc004d9cf"
DEPLOYMENT_TARGET="${CODEX_WAND_MACOS_DEPLOYMENT_TARGET:-12.0}"
WORK_ROOT="$ROOT/.build/codexwand-blackhole-driver"
SOURCE_ROOT="$WORK_ROOT/BlackHole"
PATCH="$ROOT/third_party/blackhole/blackhole-device-usb.patch"
OUTPUT="$ROOT/dist/CodexWandBlackHole2ch.driver"
PRODUCT_NAME="CodexWandBlackHole2ch"
BUNDLE_ID="com.jinsihou.CodexWandBlackHole2ch"
DEFINITIONS='$GCC_PREPROCESSOR_DEFINITIONS kDriver_Name=\"CodexWand\ BlackHole\" kPlugIn_BundleID=\"com.jinsihou.CodexWandBlackHole2ch\" kNumber_Of_Channels=2'
RELEASE_SIGN=0

for arg in "$@"; do
  case "$arg" in
    --release-sign) RELEASE_SIGN=1 ;;
    *) print -u2 "unknown argument: $arg"; exit 1 ;;
  esac
done

if ! command -v git >/dev/null 2>&1; then
  print -u2 "Missing required command: git"
  exit 1
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  print -u2 "Missing required command: xcodebuild. Install Xcode before building the compatibility driver."
  exit 1
fi
if [[ ! "$DEPLOYMENT_TARGET" =~ '^[0-9]+\.[0-9]+$' ]]; then
  print -u2 "CODEX_WAND_MACOS_DEPLOYMENT_TARGET must be a major.minor version"
  exit 1
fi

SIGNING_IDENTITY="-"
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  SIGNING_IDENTITY="${CODEX_WAND_CODESIGN_IDENTITY:-}"
  if [[ "$SIGNING_IDENTITY" != "Developer ID Application:"* ]]; then
    print -u2 "--release-sign requires CODEX_WAND_CODESIGN_IDENTITY to name a Developer ID Application identity"
    exit 1
  fi
  if ! security find-identity -v -p codesigning 2>/dev/null | rg -Fq "\"$SIGNING_IDENTITY\""; then
    print -u2 "Developer ID Application identity is not available in the current keychain"
    exit 1
  fi
fi

case "$WORK_ROOT" in
  "$ROOT"/.build/codexwand-blackhole-driver) ;;
  *) print -u2 "refusing to clean unexpected work path: $WORK_ROOT"; exit 1 ;;
esac
case "$OUTPUT" in
  "$ROOT"/dist/*.driver) ;;
  *) print -u2 "refusing to replace unexpected output path: $OUTPUT"; exit 1 ;;
esac

rm -rf -- "$WORK_ROOT" "$OUTPUT"
mkdir -p "${WORK_ROOT:h}" "${OUTPUT:h}"
git clone --depth 1 --branch "$BLACKHOLE_TAG" \
  https://github.com/ExistentialAudio/BlackHole.git "$SOURCE_ROOT"

if [[ "$(git -C "$SOURCE_ROOT" rev-parse HEAD)" != "$BLACKHOLE_COMMIT" ]]; then
  print -u2 "Unexpected BlackHole revision; expected $BLACKHOLE_COMMIT"
  exit 1
fi
git -C "$SOURCE_ROOT" apply --check "$PATCH"
git -C "$SOURCE_ROOT" apply "$PATCH"
rg -U -q 'case kAudioDevicePropertyTransportType:(?s:.*?)kAudioDeviceTransportTypeUSB' \
  "$SOURCE_ROOT/BlackHole/BlackHole.c"

xcodebuild \
  -project "$SOURCE_ROOT/BlackHole.xcodeproj" \
  -target BlackHole \
  -configuration Release \
  -sdk macosx \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  CODE_SIGNING_ALLOWED=NO \
  PRODUCT_NAME="$PRODUCT_NAME" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  GCC_PREPROCESSOR_DEFINITIONS="$DEFINITIONS" \
  build

ditto --norsrc --noextattr --noqtn --noacl \
  "$SOURCE_ROOT/build/Release/$PRODUCT_NAME.driver" "$OUTPUT"
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  codesign \
    --force \
    --deep \
    --options runtime \
    --timestamp \
    --sign "$SIGNING_IDENTITY" \
    "$OUTPUT"
else
  codesign --force --deep --sign - --timestamp=none "$OUTPUT"
fi

VERIFY_ARGS=(--universal)
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  VERIFY_ARGS+=(--require-developer-id)
fi
"$ROOT/scripts/verify-codexwand-blackhole-driver.sh" "${VERIFY_ARGS[@]}" "$OUTPUT"

print "Built: $OUTPUT"
print "SIGNING IDENTITY: $SIGNING_IDENTITY"
