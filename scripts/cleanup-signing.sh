#!/usr/bin/env bash
# Removes everything scripts/install-signing.sh created: the temporary keychain, the
# provisioning profiles it installed, the keychain search list and temp files.
# Safe to run when install-signing.sh never ran (run it with `if: always()`).
set -uo pipefail

TMP_DIR="${SIGNING_TMP_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/toque-signing}"

if [ -n "${KEYCHAIN_PATH:-}" ] && [ -f "$KEYCHAIN_PATH" ]; then
  security delete-keychain "$KEYCHAIN_PATH" && echo "OK: temporary keychain deleted" \
    || echo "::warning::could not delete $KEYCHAIN_PATH"
fi

if [ -f "$TMP_DIR/keychains-before.txt" ]; then
  restore=()
  while IFS= read -r kc; do [ -n "$kc" ] && restore+=("$kc"); done < "$TMP_DIR/keychains-before.txt"
  if [ "${#restore[@]}" -gt 0 ]; then
    security list-keychains -d user -s "${restore[@]}" || true
  fi
fi

if [ -f "$TMP_DIR/state.env.profiles" ]; then
  while IFS= read -r profile; do
    [ -n "$profile" ] && rm -f "$profile"
  done < "$TMP_DIR/state.env.profiles"
  echo "OK: provisioning profiles removed"
fi

rm -rf "$TMP_DIR"
exit 0
