#!/usr/bin/env bash
# Fails loudly, naming every missing variable, before any upload is attempted.
# Usage: scripts/require-secrets.sh NAME [NAME...]   (values come from the environment)
set -euo pipefail

missing=()
for name in "$@"; do
  if [ -z "${!name:-}" ]; then
    missing+=("$name")
  fi
done

if [ "${#missing[@]}" -gt 0 ]; then
  echo "::error::Missing repository secret(s): ${missing[*]}"
  echo "Nothing was uploaded. Add them with 'gh secret set <NAME>' (see docs/CI.md)." >&2
  exit 1
fi
echo "All required secrets are set: $*"
