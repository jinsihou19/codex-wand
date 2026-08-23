#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
OUTPUT_DIR="$ROOT/dist"
DRIVER="$OUTPUT_DIR/CodexWandBlackHole2ch.driver"
APP="$OUTPUT_DIR/Codex 魔杖.app"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$ROOT/Resources/Info.plist")"
INSTALL_PACKAGE="$OUTPUT_DIR/安装 Codex 魔杖与兼容麦克风.pkg"
UNINSTALL_PACKAGE="$OUTPUT_DIR/卸载 CodexWand BlackHole 2ch.pkg"
WORK_DIR="$(mktemp -d "$OUTPUT_DIR/.codexwand-blackhole-package.XXXXXX")"
PAYLOAD_ROOT="$WORK_DIR/payload"
INSTALL_SCRIPTS="$WORK_DIR/install-scripts"
UNINSTALL_SCRIPTS="$WORK_DIR/uninstall-scripts"
UNSIGNED_INSTALL_PACKAGE="$WORK_DIR/install-unsigned.pkg"
UNSIGNED_UNINSTALL_PACKAGE="$WORK_DIR/uninstall-unsigned.pkg"
RELEASE_SIGN=0

for arg in "$@"; do
  case "$arg" in
    --release-sign) RELEASE_SIGN=1 ;;
    *) print -u2 "unknown argument: $arg"; exit 1 ;;
  esac
done

cleanup() {
  case "$WORK_DIR" in
    "$OUTPUT_DIR/.codexwand-blackhole-package."*) rm -rf -- "$WORK_DIR" ;;
    *) print -u2 "refusing to clean unexpected work path: $WORK_DIR" ;;
  esac
}
trap cleanup EXIT

INSTALLER_IDENTITY=""
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  INSTALLER_IDENTITY="${CODEX_WAND_INSTALLER_IDENTITY:-}"
  if [[ "$INSTALLER_IDENTITY" != "Developer ID Installer:"* ]]; then
    print -u2 "--release-sign requires CODEX_WAND_INSTALLER_IDENTITY to name a Developer ID Installer identity"
    exit 1
  fi
  if ! security find-identity -v -p basic 2>/dev/null | rg -Fq "\"$INSTALLER_IDENTITY\""; then
    print -u2 "Developer ID Installer identity is not available in the current keychain"
    exit 1
  fi
fi

APP_VERIFY_ARGS=(--universal)
DRIVER_VERIFY_ARGS=(--universal)
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  APP_VERIFY_ARGS+=(--require-developer-id)
  DRIVER_VERIFY_ARGS+=(--require-developer-id)
fi
"$ROOT/scripts/verify-app.sh" "${APP_VERIFY_ARGS[@]}" "$APP"
"$ROOT/scripts/verify-codexwand-blackhole-driver.sh" \
  "${DRIVER_VERIFY_ARGS[@]}" "$DRIVER"

rm -f -- "$INSTALL_PACKAGE" "$UNINSTALL_PACKAGE"
mkdir -p "$PAYLOAD_ROOT/Applications" "$PAYLOAD_ROOT/Library/Audio/Plug-Ins/HAL"
ditto --norsrc --noextattr --noqtn --noacl \
  "$APP" "$PAYLOAD_ROOT/Applications/Codex 魔杖.app"
ditto --norsrc --noextattr --noqtn --noacl \
  "$DRIVER" "$PAYLOAD_ROOT/Library/Audio/Plug-Ins/HAL/CodexWandBlackHole2ch.driver"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/packaging/codexwand-blackhole/install" "$INSTALL_SCRIPTS"
ditto --norsrc --noextattr --noqtn --noacl \
  "$ROOT/packaging/codexwand-blackhole/uninstall" "$UNINSTALL_SCRIPTS"

COPYFILE_DISABLE=1 pkgbuild \
  --root "$PAYLOAD_ROOT" \
  --scripts "$INSTALL_SCRIPTS" \
  --identifier "com.jinsihou.CodexWand.installer" \
  --version "$VERSION" \
  --install-location / \
  --ownership recommended \
  "$UNSIGNED_INSTALL_PACKAGE"

COPYFILE_DISABLE=1 pkgbuild \
  --nopayload \
  --scripts "$UNINSTALL_SCRIPTS" \
  --identifier "com.jinsihou.CodexWandBlackHole2ch.uninstaller" \
  --version "$VERSION" \
  "$UNSIGNED_UNINSTALL_PACKAGE"

if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  productsign --sign "$INSTALLER_IDENTITY" \
    "$UNSIGNED_INSTALL_PACKAGE" "$INSTALL_PACKAGE"
  productsign --sign "$INSTALLER_IDENTITY" \
    "$UNSIGNED_UNINSTALL_PACKAGE" "$UNINSTALL_PACKAGE"
else
  mv "$UNSIGNED_INSTALL_PACKAGE" "$INSTALL_PACKAGE"
  mv "$UNSIGNED_UNINSTALL_PACKAGE" "$UNINSTALL_PACKAGE"
fi

VERIFY_ARGS=()
if [[ "$RELEASE_SIGN" -eq 1 ]]; then
  VERIFY_ARGS+=(--require-developer-id)
fi
"$ROOT/scripts/verify-codexwand-blackhole-pkg.sh" \
  "${VERIFY_ARGS[@]}" "$INSTALL_PACKAGE" install
"$ROOT/scripts/verify-codexwand-blackhole-pkg.sh" \
  "${VERIFY_ARGS[@]}" "$UNINSTALL_PACKAGE" uninstall

print "Built: $INSTALL_PACKAGE"
print "Built: $UNINSTALL_PACKAGE"
