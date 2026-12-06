#!/usr/bin/env bash
# Fails loudly, naming every missing variable, before anything is built or uploaded.
# Usage: scripts/require-secrets.sh [NAME...]
#   No arguments: checks the full set needed for a signed TestFlight/App Store build.
#   Values come from the environment (GitHub secrets in CI; see docs/CI.md).
set -euo pipefail

SIGNING_AND_UPLOAD=(
  BUILD_CERTIFICATE_BASE64
  P12_PASSWORD
  KEYCHAIN_PASSWORD
  PROFILE_APP_BASE64
  PROFILE_WIDGET_BASE64
  PROFILE_NAME_APP
  PROFILE_NAME_WIDGET
  ASC_KEY_ID
  ASC_ISSUER_ID
  ASC_KEY_CONTENT
)

if [ "$#" -gt 0 ]; then
  names=("$@")
else
  names=("${SIGNING_AND_UPLOAD[@]}")
fi

missing=()
for name in "${names[@]}"; do
  if [ -z "${!name:-}" ]; then
    missing+=("$name")
  fi
done

if [ "${#missing[@]}" -gt 0 ]; then
  echo "::error::Missing repository secret(s) (${#missing[@]} of ${#names[@]}): ${missing[*]}"
  for name in "${missing[@]}"; do
    echo "::error::  - $name is not set" >&2
  done
  echo "Nothing was built or uploaded. Add them with 'gh secret set <NAME>' (see docs/CI.md)." >&2
  exit 1
fi
echo "All ${#names[@]} required secrets are set."
