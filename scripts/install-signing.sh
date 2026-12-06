#!/usr/bin/env bash
# Imports the distribution signing material from environment variables (GitHub secrets)
# into a temporary keychain, and installs the two provisioning profiles where Xcode looks.
# Nothing is written into the repository. Pair with scripts/cleanup-signing.sh (run with
# `if: always()`). Works on a macOS runner; not meant to be run on a developer Mac.
#
# Required env: KEYCHAIN_PASSWORD, BUILD_CERTIFICATE_BASE64, P12_PASSWORD,
#               PROFILE_APP_BASE64, PROFILE_WIDGET_BASE64, PROFILE_NAME_APP, PROFILE_NAME_WIDGET
set -euo pipefail

fail() { echo "::error::$*"; echo "install-signing: $*" >&2; exit 1; }

scripts/require-secrets.sh KEYCHAIN_PASSWORD BUILD_CERTIFICATE_BASE64 P12_PASSWORD \
  PROFILE_APP_BASE64 PROFILE_WIDGET_BASE64 PROFILE_NAME_APP PROFILE_NAME_WIDGET >/dev/null

TMP_DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/toque-signing"
mkdir -p "$TMP_DIR"
KEYCHAIN_PATH="$TMP_DIR/build.keychain-db"
P12_PATH="$TMP_DIR/build_certificate.p12"
PROFILES_DIR="$HOME/Library/MobileDevice/Provisioning Profiles"
STATE_FILE="$TMP_DIR/state.env"   # what cleanup-signing.sh must undo

# Remember the keychain search list so it can be restored afterwards.
security list-keychains -d user | tr -d '"' | sed 's/^ *//' | grep -v '^$' > "$TMP_DIR/keychains-before.txt" || true

# 1. Temporary keychain, unlocked, default for this job.
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security default-keychain -d user -s "$KEYCHAIN_PATH"
keychains=("$KEYCHAIN_PATH")
while IFS= read -r kc; do
  [ -n "$kc" ] && [ "$kc" != "$KEYCHAIN_PATH" ] && keychains+=("$kc")
done < "$TMP_DIR/keychains-before.txt"
security list-keychains -d user -s "${keychains[@]}"

# 2. Distribution certificate (.p12) from the secret.
printf '%s' "$BUILD_CERTIFICATE_BASE64" | base64 --decode > "$P12_PATH"
security import "$P12_PATH" -k "$KEYCHAIN_PATH" -P "$P12_PASSWORD" -f pkcs12 \
  -T /usr/bin/codesign -T /usr/bin/security
rm -f "$P12_PATH"
# Let codesign use the private key without a UI prompt.
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" >/dev/null

if ! security find-identity -v -p codesigning "$KEYCHAIN_PATH" | grep -q "Apple Distribution"; then
  security find-identity -p codesigning "$KEYCHAIN_PATH" || true
  fail "no valid 'Apple Distribution' identity after import (wrong .p12, wrong P12_PASSWORD, or missing Apple intermediate certificate)"
fi
echo "OK: distribution identity imported into $KEYCHAIN_PATH"

# 3. Provisioning profiles, named by the UUID inside each profile, so Xcode finds them.
mkdir -p "$PROFILES_DIR"
: > "$STATE_FILE.profiles"
install_profile() {
  local label="$1" b64="$2" expected_name="$3"
  local src="$TMP_DIR/$label.mobileprovision" plist="$TMP_DIR/$label.plist"
  printf '%s' "$b64" | base64 --decode > "$src"
  security cms -D -i "$src" > "$plist" || fail "$label: profile is not a valid CMS-signed .mobileprovision"
  local uuid name
  uuid=$(plutil -extract UUID raw - < "$plist")
  name=$(plutil -extract Name raw - < "$plist")
  [ -n "$uuid" ] || fail "$label: no UUID in profile"
  if [ "$name" != "$expected_name" ]; then
    fail "$label: profile is named '$name' but PROFILE_NAME expects '$expected_name'"
  fi
  local dest="$PROFILES_DIR/$uuid.mobileprovision"
  mv "$src" "$dest"
  echo "$dest" >> "$STATE_FILE.profiles"
  echo "OK: $label profile '$name' installed as $uuid.mobileprovision"
}
install_profile app "$PROFILE_APP_BASE64" "$PROFILE_NAME_APP"
install_profile widget "$PROFILE_WIDGET_BASE64" "$PROFILE_NAME_WIDGET"
rm -f "$TMP_DIR"/*.plist

# 4. Hand the state to later steps.
{
  echo "KEYCHAIN_PATH=$KEYCHAIN_PATH"
  echo "SIGNING_TMP_DIR=$TMP_DIR"
} > "$STATE_FILE"
if [ -n "${GITHUB_ENV:-}" ]; then
  cat "$STATE_FILE" >> "$GITHUB_ENV"
fi
