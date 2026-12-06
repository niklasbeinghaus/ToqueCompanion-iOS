#!/usr/bin/env bash
# Static checks on the project's data files: localization completeness, plist and
# entitlement lint, StoreKit config, project wiring, shell and Ruby syntax.
#
# Usage: scripts/check-data.sh            (run from anywhere; exits non-zero on the first failing group)
#        Same command as the "test" job in .github/workflows/ci.yml, so a CI failure reproduces locally.
#
# Requires macOS (plutil, ruby) and python3. Nothing is modified.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

failures=0
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
pass() { echo "OK:   $*"; }

# 1. Every key in Shared/Localizable.xcstrings has a non-empty en, de and fr value.
xcstrings="Shared/Localizable.xcstrings"
if [ -f "$xcstrings" ]; then
  missing=$(python3 - "$xcstrings" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
bad = []
for key, entry in data.get("strings", {}).items():
    if entry.get("shouldTranslate") is False:
        continue
    locs = entry.get("localizations", {})
    for lang in ("en", "de", "fr"):
        value = (locs.get(lang, {}).get("stringUnit", {}) or {}).get("value")
        if not isinstance(value, str) or value.strip() == "":
            bad.append(f"{lang}: {key!r}")
for line in bad:
    print(line)
PY
  )
  count=$(printf '%s' "$missing" | grep -c . || true)
  if [ "$count" -gt 0 ]; then
    fail "$xcstrings: $count missing or empty translation(s):"
    printf '%s\n' "$missing" | sed 's/^/        /'
  else
    pass "$xcstrings: every key has non-empty en, de, fr"
  fi
else
  fail "$xcstrings not found"
fi

# 2. plist / privacy manifest / entitlements are well-formed (plutil) ...
while IFS= read -r file; do
  if plutil -lint "$file" >/dev/null 2>&1; then
    pass "plutil -lint $file"
  else
    fail "plutil -lint $file"
    plutil -lint "$file" 2>&1 | sed 's/^/        /'
  fi
done < <(find . -name Info.plist -not -path './ToqueKit/.build/*' -not -path '*/build/*' -not -path './.git/*' | sort; \
         ls App/PrivacyInfo.xcprivacy App/ToqueCompanion.entitlements 2>/dev/null)

# ... and the StoreKit configuration is JSON.
if python3 -m json.tool App/ToqueCompanion.storekit >/dev/null 2>&1; then
  pass "json: App/ToqueCompanion.storekit"
else
  fail "json: App/ToqueCompanion.storekit is not valid JSON"
fi

# 3. project.yml wiring: the scheme names the StoreKit file, and the privacy manifest exists.
if grep -q 'storeKitConfiguration: App/ToqueCompanion.storekit' project.yml; then
  pass "project.yml scheme uses App/ToqueCompanion.storekit"
else
  fail "project.yml no longer names App/ToqueCompanion.storekit in its scheme"
fi
if [ -f App/PrivacyInfo.xcprivacy ]; then
  pass "App/PrivacyInfo.xcprivacy exists"
else
  fail "App/PrivacyInfo.xcprivacy is missing"
fi

# 4. Shell scripts parse.
for script in scripts/*.sh; do
  if bash -n "$script"; then
    pass "bash -n $script"
  else
    fail "bash -n $script"
  fi
done

# 5. Fastlane files parse as Ruby.
for file in fastlane/Fastfile fastlane/Appfile; do
  if ruby -c "$file" >/dev/null 2>&1; then
    pass "ruby -c $file"
  else
    fail "ruby -c $file"
    ruby -c "$file" 2>&1 | sed 's/^/        /'
  fi
done

echo
if [ "$failures" -gt 0 ]; then
  echo "check-data: $failures check(s) failed"
  exit 1
fi
echo "check-data: all checks passed"
