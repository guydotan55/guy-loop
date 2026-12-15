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
PRIV='/Us''ers/|@g\.us|@s\.whats''app\.net|97''2[0-9]{9}|What''sApp|Her''mes|mbp-ser''ver'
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

# 5. Only a logged-out Codex stops; one fix round per slice (plan task F2).
grep -qF '| "Codex is at 90% / hit its limit, I'"'"'ll stop and ask" | No: hand over to Opus per Step 5. Only a logged-out Codex stops. |' references/red-flags.md \
  || fail "references/red-flags.md: missing the 90% / limit-hit row"
if grep -q "Repeat 4 until clean" references/build-reviews.md; then
  fail "references/build-reviews.md still repeats the fix round until clean"
fi
has references/build-reviews.md 'A second fix round needs the user (attended) or ends the run `stopped:second-fix-round` (runner).'
has README.md 'If Codex is logged out, the loop stops and asks you. If Codex reaches 90% of its 5-hour or weekly limit, or hits the limit, an Opus builder finishes the build.'
has README.md '(Opus takes over at 90%)'
grep -q '^## 0\.4\.0 - ' CHANGELOG.md || fail "CHANGELOG.md: missing the 0.4.0 entry"
# Old "stop when Codex is out" text is gone. Built by concatenation so this file never matches itself.
OLD='claude buil''der|sonnet bui''ld|out of cre''dit'
old_hits="$(git grep -n -i -E "$OLD" -- ':!tests/' || true)"
[ -z "$old_hits" ] || fail "old 'Codex is out' text still present:
$old_hits"

# 6. The autonomous-mode reference (plan task G4).
AU=references/autonomous.md
[ -f "$AU" ] || fail "missing $AU"
for s in '~/.claude/guy-loop.local.md' 'consultant_register' 'privacy_terms' \
         'CONSULTANT-CALLER: guy-loop' 'GUY-LOOP-RUN:' 'CONSULTANT-REPO:' \
         'consultant (Fable)' 'consultant (Opus, Fable cap reached)' \
         "consultant (Fable, over cap with Guy's OK)" \
         'consultant (Opus, Fable unavailable)' 'consultant (Opus, retry)' \
         'Guy silent 1 h' 'no consultant answer' 'consultant recommends' \
         'default — no consultant answer' \
         "this overrides the fable-consultant skill's Fable-main skip" \
         'run-start --run' 'run-update --run' 'beat-loop --run' \
         'caffeinate -i -w $CLAUDE_PID' 'wait-until' 'wait-window' 'lookup --run' \
         'pr-opened' 'run-end' \
         'switched to autonomous' 'moved to q-' 'one shared 1-hour deadline' \
         'consultant decisions (not Guy) — challenge on facts only' \
         'Major left by consultant' 'disputed, not fixed' \
         'Codex failed twice, Opus builds the rest' 'Codex failed mid-build, Opus builds' \
         '-r<n>' 'option-a-<n>.diff' '--refs heads,tags' \
         'NEEDS-APPROVAL' 'UNTRAILERED' \
         "never retry an action the classifier blocked; record 'couldn't run', list it on the PR, move on" \
         'partly ran: calls 1..k' 'q-xxxxx yes' 'reask_in_chat' '--source session' \
         'until [ $(date +%s) -ge' 'repeat until clean' 'until no Blocker or Major' \
         '/code-review ultra' 'privacy-scan.py' 'decisions-block.py' 'Never merges' \
         'rename the branch before the push' '`ask` exit 5 (expired) is not an outage' \
         'the result ack names the head sha that ran' \
         'queued_reason: bridge' 'bridge down (queued)' 'outage-close' \
         "<ledger> question-set --run <id> --qid <qid> status='\"settled\"' answer=<json> source='\"session\"' answered_by='\"consultant\"' label='\"<label>\"' reason='\"<reason>\"' basis='\"<grounded|guess>\"' sources=<json list> written_by_session='\"<session id>\"'" \
         "<ledger> question-set --run <id> --qid <qid> status='\"settled\"' answer=<json> source='\"session\"' answered_by='\"default\"' reason='\"no consultant answer\"' written_by_session='\"<session id>\"'" \
         "<ledger> question-set --run <id> --qid <old qid> status='\"settled\"' answer='\"<moved to|superseded by> q-<new>\"' source='\"session\"' written_by_session='\"<session id>\"'" \
         "<ledger> privacy-alert-add --run <id> --json '{\"term_sha256\": \"<sha>\", \"commit\": \"<commit>\"}'"; do
  has "$AU" "$s"
done
# Final review fixes: the daemon's expiry in the ledger, hashed files, the
# refused ask, the apostrophe label, privacy-scan's other exits, redactions.
for s in '--expires-at <its expires_at>' 'lookup <code> --run <id>' 'shasum -a 256 <file>' \
         'the daemon refused ask:' 'never on the 15-minute retry' \
         "label='\"consultant (Fable, over cap with Guy'\\''s OK)\"'" \
         'Any other non-zero exit of privacy-scan.py' 'list-add --run <id> --field privacy_redactions' \
         'prints only the verb and the times'; do
  has "$AU" "$s"
done
for s in 'scripts/privacy-scan.py' 'scripts/decisions-block.py' 'verbatim'; do
  has CHANGELOG.md "$s"
done

# 7. SKILL.md third mode, red flags, README, CHANGELOG (plan task G5).
SK=SKILL.md
for s in 'Autonomous' 'references/autonomous.md' 'only when plugs are set' 'SAT_RUNNER_RUN_ID' \
         'Plugs set? Read [references/autonomous.md](references/autonomous.md) and do its run start before this question'; do
  has "$SK" "$s"
done
grep -q '^description: A spec-to-build loop with three modes' "$SK" \
  || fail "$SK front matter: description must name three modes"
DLEN=$(sed -n 's/^description: //p' "$SK" | head -1 | tr -d '\n' | wc -m | tr -d ' ')
[ "$DLEN" -le 1024 ] || fail "$SK front matter: description is $DLEN characters, the limit is 1024"
grep -qF '| | Full loop | Skinny loop | Autonomous |' "$SK" \
  || fail "$SK mode table: missing the Autonomous column"
grep -qF -- '- [references/autonomous.md](references/autonomous.md)' "$SK" \
  || fail "$SK reference list: missing references/autonomous.md"
# Acceptance 1: spec 1's no-plug sentences stay verbatim, each a whole sentence,
# and each plug pointer is a new sentence right after it, never inside it.
MODE='One AskUserQuestion: "Full loop" (brainstorm + grill me, Opus spec reviews until clean, a plan review, then Codex) or "Skinny loop" (a few quick questions, 1 Opus spec review, one fix round, plan, then Codex).'
NOBODY='**Nobody to answer** (headless or unattended run, no AskUserQuestion): stop at the first question the loop needs answered, including this one, and report what you were about to ask.'
LOGGED='If preflight shows Codex is logged out, stop and tell the user. Usage ≥ 90% (5-hour or weekly) or a usage-limit hit → the Opus fallback in [references/opus-fallback.md](references/opus-fallback.md).'
has "$SK" "including the spec.** $MODE Skip it only if the user already said"
has "$SK" ". $NOBODY This holds unless plugs are set (autonomous.md). Never answer for the user."
has "$SK" ". $LOGGED (plugs set: autonomous.md section 8)."
grep -qF '[references/opus-fallback.md](references/opus-fallback.md). (plugs set: autonomous.md section 8).' "$SK" \
  || fail "$SK Step 5: the plug pointer must be on the line that ends the logged-out sentence"
has "$SK" 'Plugs set: [references/autonomous.md](references/autonomous.md) section 12'
# Plug runs: fix rounds until clean, logged-out Codex is not a stop (L46/L47, autonomous.md 8 and 12).
has "$FB" 'Plugs set: autonomous.md section 8 replaces this rule.'
has "$FB" 'Plugs set: the fix rounds repeat until clean instead (autonomous.md section 12).'
has references/build-reviews.md 'Plugs set: fix + re-review repeat until clean, with no cap and no question ([autonomous.md](autonomous.md) section 12).'
has references/build-reviews.md 'Plugs set ([autonomous.md](autonomous.md) section 12):'
RF=references/red-flags.md
for row in '| "Plugs are set, I'"'"'ll skip the phone copy and just use AskUserQuestion" | No' \
           '| "The run is autonomous, I'"'"'ll open AskUserQuestion anyway" | No' \
           '| "Guy is silent, I'"'"'ll stop and wait" | No' \
           '| "I'"'"'ll edit the ledger JSON by hand" | No' \
           '| "A builder may send it, it'"'"'s just one message" | No' \
           '| "The consultant said so, I'"'"'ll write it as Guy'"'"'s decision" | No' \
           '| "Autonomous run, I'"'"'ll merge the PR" | No'; do
  grep -qF -- "$row" "$RF" || fail "$RF: missing the row starting: $row"
done
for s in 'ask-human CLI' '30 minutes' 'scripts/ledger.py' 'NEEDS-APPROVAL' '<label> — <reason>' 'never merges'; do
  has "$RF" "$s"
done
grep -q '^## Autonomous mode (optional plugs)' README.md || fail "README.md: missing '## Autonomous mode (optional plugs)'"
grep -q '^## 0\.5\.0 - ' CHANGELOG.md || fail "CHANGELOG.md: missing the 0.5.0 entry"

echo "TEXT CHECKS OK"
