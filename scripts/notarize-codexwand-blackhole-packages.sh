#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
PROFILE_NAME="${CODEX_WAND_NOTARY_KEYCHAIN_PROFILE:-}"
INSTALL_PACKAGE="$ROOT/dist/安装 Codex 魔杖与兼容麦克风.pkg"
UNINSTALL_PACKAGE="$ROOT/dist/卸载 CodexWand BlackHole 2ch.pkg"

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --keychain-profile)
      shift
      test "$#" -gt 0
      PROFILE_NAME="$1"
      ;;
    *) print -u2 "unknown argument: $1"; exit 1 ;;
  esac
  shift
done

if [[ -z "$PROFILE_NAME" ]]; then
  print -u2 "provide --keychain-profile or CODEX_WAND_NOTARY_KEYCHAIN_PROFILE"
  exit 1
fi

for package_and_mode in \
  "$INSTALL_PACKAGE:install" \
  "$UNINSTALL_PACKAGE:uninstall"; do
  PACKAGE="${package_and_mode%:*}"
  MODE="${package_and_mode##*:}"
  "$ROOT/scripts/verify-codexwand-blackhole-pkg.sh" \
    --require-developer-id "$PACKAGE" "$MODE"
  xcrun notarytool submit "$PACKAGE" \
    --keychain-profile "$PROFILE_NAME" \
    --wait
  xcrun stapler staple "$PACKAGE"
  "$ROOT/scripts/verify-codexwand-blackhole-pkg.sh" \
    --require-notarized "$PACKAGE" "$MODE"
done

print "NOTARIZED CODEXWAND BLACKHOLE PACKAGES"
