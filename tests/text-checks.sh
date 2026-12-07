#!/usr/bin/env bash
# Text checks for the guy-loop skill. Run from anywhere: bash tests/text-checks.sh
set -euo pipefail

cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }

# has FILE TEXT: FILE contains TEXT, with line breaks folded into single spaces
# so wrapped prose still matches. No pipe into grep -q (pipefail + SIGPIPE).
has() {
  local flat
  flat="$(tr '\n' ' ' < "$1" | tr -s ' ')"
  case "$flat" in
    *"$2"*) ;;
    *) fail "$1 is missing: $2" ;;
  esac
}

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

# 4. Step 5 hands the build to Opus at 90% Codex usage (plan task F1).
grep -qF '| Build | Codex via codex-use (Opus takes over at 90%) | Codex via codex-use (Opus takes over at 90%) |' SKILL.md \
  || fail "SKILL.md mode table: Build row must say '(Opus takes over at 90%)' in both columns"
has SKILL.md 'If preflight shows Codex is logged out, stop and tell the user. Usage ≥ 90% (5-hour or weekly) or a usage-limit hit → the Opus fallback in [references/opus-fallback.md](references/opus-fallback.md).'
FB=references/opus-fallback.md
[ -f "$FB" ] || fail "missing $FB"
for s in '--usage-stop 90' 'codex-handover.sh' '--finish' '--audit' \
         'stopped:dirty-tree' 'stopped:handover' 'NEEDS-APPROVAL' 'Plan-Task: fix-' \
         'codex-wip.patch' 'max+1' 'Codex at N% (5-hour|weekly), Opus took over from task K' \
         'NO COMMIT IN 20 MIN' '--tasks' 'back to Codex'; do
  has "$FB" "$s"
done
rules="$(grep -cE '^[0-9]+\. ' "$FB" || true)"
[ "$rules" -ge 12 ] || fail "$FB must state the fallback as 12 numbered rules (found $rules)"

echo "TEXT CHECKS OK"
