#!/usr/bin/env bash
# Text checks for the guy-loop skill. Run from anywhere: bash tests/text-checks.sh
set -euo pipefail

cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }

# 1. No review-gate text left in the skill.
GATE='review gate|adversarial-review\.ok|adversarial-gate|adversarial gate|opens? the gate'
if grep -rn -i -E "$GATE" SKILL.md README.md references/; then
  fail "review-gate text still present (lines above)"
fi

# 2. The per-slice rule stays.
grep -q "^## Never an adversarial review per slice" references/build-reviews.md \
  || fail "missing '## Never an adversarial review per slice' in references/build-reviews.md"

# 3. Public-repo hygiene. Patterns are built by concatenation so this file never matches itself.
PRIV='/Us''ers/|@g\.us|@s\.whats''app\.net|97''2[0-9]{9}'
hits="$(git grep -nE "$PRIV" -- ':!tests/' || true)"
[ -z "$hits" ] || fail "private text in tracked files:
$hits"

echo "TEXT CHECKS OK"
