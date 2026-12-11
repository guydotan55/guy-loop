#!/usr/bin/env bash
# Tests for scripts/*.py (autonomous mode). Run from anywhere: bash tests/scripts.test.sh
# Every test uses a temp XDG_STATE_HOME, never the real ~/.local/state.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
PY="${PYTHON:-python3}"
LEDGER="$ROOT/scripts/ledger.py"
FIX="$ROOT/tests/fixtures/ledger.v1.json"
VEC="$ROOT/tests/fixtures/canonical-vectors.json"
FIX_RUN='run-20261207-1430-a1b2'

# Pinned by the ask-human CLI's own test suite; both repos keep byte-identical copies.
FIXTURE_SHA='c3e35131f301a9c4fe30c7764e0ac85529e3d55bd6e1bd76be29ece2b5a8b649'
VECTORS_SHA='ba183b65df3a8900ce4d704e9fe6e8db269ef8523875783de3b487ab48f5976f'

TMPROOT="${TMPDIR:-/tmp}"
TMP="$(mktemp -d "${TMPROOT%/}/guy-loop-scripts-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export XDG_STATE_HOME="$TMP/state"
STATE="$XDG_STATE_HOME/guy-loop"

PASS=0
FAILED=0
FAILS=''

ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAILED=$((FAILED + 1)); FAILS="$FAILS
  $1"; echo "FAIL $1${2:+: $2}"; }

sha() { "$PY" -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"; }

# jget FILE EXPR: print a Python expression evaluated on the JSON object `l`.
# Test-only helper: EXPR is always a literal written in this file, never input.
jget() { "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }

# new_run: init a fresh run; sets RUN and RFILE.
new_run() {
  local out
  out="$("$PY" "$LEDGER" init --machine "${1:-mac}")" || return 1
  RUN="${out%% *}"
  RFILE="${out#* }"
}

reset_state() { rm -rf "$XDG_STATE_HOME"; }

# ---------------------------------------------------------------------------

t_fixture_sha() {
  local got
  got="$(sha "$FIX")"
  [ "$got" = "$FIXTURE_SHA" ] || { bad fixture_sha "$got"; return; }
  got="$(sha "$VEC")"
  [ "$got" = "$VECTORS_SHA" ] || { bad fixture_sha "vectors $got"; return; }
  ok fixture_sha
}

t_show_fixture() {
  reset_state
  mkdir -p "$STATE"
  cp "$FIX" "$STATE/$FIX_RUN.json"
  local out
  out="$("$PY" "$LEDGER" show --run "$FIX_RUN")" || { bad show_fixture "exit $?"; return; }
  printf '%s' "$out" > "$TMP/show.json"
  local got
  got="$(jget "$TMP/show.json" '(l["step"], l["updated_at"], l["state"], l["codex_attempt"])')" \
    || { bad show_fixture "show output is not JSON"; return; }
  [ "$got" = "('build:slice-2', 1765110000, 'running', '/tmp/guy-loop-fixture/codex/attempt-1')" ] \
    || { bad show_fixture "$got"; return; }
  # The fingerprint fields exist.
  got="$(jget "$TMP/show.json" 'all(k in l for k in ("step", "updated_at", "codex_attempt"))')"
  [ "$got" = True ] || { bad show_fixture "fingerprint fields missing"; return; }
  # ran is derived from <run-id>.ran.jsonl: none yet, then (q-9xk4t, 1).
  got="$(jget "$TMP/show.json" '[c["ran"] for c in l["questions"][2]["irreversible"]["calls"]]')"
  [ "$got" = '[False, False]' ] || { bad show_fixture "ran before: $got"; return; }
  printf '%s\n%s\n' '{"code":"q-9xk4t","i":1,"at":1765106000}' 'torn{' > "$STATE/$FIX_RUN.ran.jsonl"
  "$PY" "$LEDGER" show --run "$FIX_RUN" > "$TMP/show.json" || { bad show_fixture "second show"; return; }
  got="$(jget "$TMP/show.json" '[c["ran"] for c in l["questions"][2]["irreversible"]["calls"]]')"
  [ "$got" = '[True, False]' ] || { bad show_fixture "ran after: $got"; return; }
  # show never writes: the file is still byte-identical to the fixture.
  [ "$(sha "$STATE/$FIX_RUN.json")" = "$FIXTURE_SHA" ] || { bad show_fixture "show changed the file"; return; }
  ok show_fixture
}

t_show_rejects_bad() {
  reset_state
  mkdir -p "$STATE"
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["version"]=2; json.dump(l, open(sys.argv[2],"w"))' \
    "$FIX" "$STATE/$FIX_RUN.json"
  if "$PY" "$LEDGER" show --run "$FIX_RUN" > /dev/null 2>&1; then bad show_rejects_bad "version 2 accepted"; return; fi
  if "$PY" "$LEDGER" show --run 'run-x' > /dev/null 2>&1; then bad show_rejects_bad "bad run id accepted"; return; fi
  ok show_rejects_bad
}

t_init() {
  reset_state
  local out
  out="$("$PY" "$LEDGER" init --machine server)" || { bad init "exit $?"; return; }
  RUN="${out%% *}"
  RFILE="${out#* }"
  printf '%s' "$RUN" | grep -Eq '^run-[0-9]{8}-[0-9]{4}-[0-9a-f]{4}$' || { bad init "run id $RUN"; return; }
  [ "$RFILE" = "$STATE/$RUN.json" ] || { bad init "path $RFILE"; return; }
  [ -f "$RFILE" ] || { bad init "no file"; return; }
  local got
  got="$(jget "$RFILE" 'all(k in l for k in ("version","run_id","machine","mode","state","step","updated_at","worktree","pid","codex_attempt","questions","outages","skipped","fable_count"))')"
  [ "$got" = True ] || { bad init "missing fields"; return; }
  got="$(jget "$RFILE" '(l["version"], l["run_id"], l["machine"], l["state"], l["worktree"], l["codex_attempt"], l["questions"], l["outages"], l["skipped"], l["fable_count"], type(l["pid"]).__name__, type(l["updated_at"]).__name__)')"
  [ "$got" = "(1, '$RUN', 'server', 'running', None, None, [], [], [], 0, 'int', 'int')" ] || { bad init "$got"; return; }
  if "$PY" "$LEDGER" init --machine laptop > /dev/null 2>&1; then bad init "bad machine accepted"; return; fi
  # Two inits never share a run id.
  local out2
  out2="$("$PY" "$LEDGER" init --machine mac)" || { bad init "second init"; return; }
  [ "${out2%% *}" != "$RUN" ] || { bad init "same run id twice"; return; }
  ok init
}

t_progress_vs_set() {
  reset_state
  new_run || { bad progress_vs_set "init"; return; }
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["updated_at"]=1000; json.dump(l, open(sys.argv[1],"w"))' "$RFILE"
  "$PY" "$LEDGER" set --run "$RUN" 'mode="autonomous"' 'worktree="/tmp/wt"' 'fable_count=2' 'codex_attempt="/tmp/a1"' \
    || { bad progress_vs_set "set exit"; return; }
  local got
  got="$(jget "$RFILE" '(l["updated_at"], l["mode"], l["worktree"], l["fable_count"], l["codex_attempt"])')"
  [ "$got" = "(1000, 'autonomous', '/tmp/wt', 2, '/tmp/a1')" ] || { bad progress_vs_set "after set: $got"; return; }
  if "$PY" "$LEDGER" set --run "$RUN" 'updated_at=5' > /dev/null 2>&1; then bad progress_vs_set "set wrote updated_at"; return; fi
  if "$PY" "$LEDGER" set --run "$RUN" 'step="x"' > /dev/null 2>&1; then bad progress_vs_set "set wrote step"; return; fi
  if "$PY" "$LEDGER" set --run "$RUN" 'fable_count=nope' > /dev/null 2>&1; then bad progress_vs_set "non-JSON value accepted"; return; fi
  [ "$(jget "$RFILE" 'l["updated_at"]')" = 1000 ] || { bad progress_vs_set "refused set changed updated_at"; return; }
  "$PY" "$LEDGER" progress --run "$RUN" --step 'build:slice-1' || { bad progress_vs_set "progress exit"; return; }
  got="$(jget "$RFILE" '(l["step"], l["updated_at"] > 1000)')"
  [ "$got" = "('build:slice-1', True)" ] || { bad progress_vs_set "after progress: $got"; return; }
  ok progress_vs_set
}

t_question_add_irreversible() {
  reset_state
  new_run || { bad question_add_irreversible "init"; return; }
  "$PY" - "$VEC" "$TMP/q3.json" <<'EOF'
import json, sys
v = {r['name']: r for r in json.load(open(sys.argv[1], encoding='utf-8'))['valid']}
c1 = dict(v['bash-simple']['call'])
c2 = dict(v['mcp-hebrew-emoji']['call'])
c2['files'] = [{'path': '/tmp/guy-loop-fixture/wt/scripts/send.sh',
                'sha256': '0df38310d81a19fe4ef65a8dc14d51738c9bbaa0e5b84b5e93d907cb45d1d06a'}]
q = {'kind': 'irreversible', 'title': 'send launch note', 'question': 'Send it?',
     'deadline_minutes': 60, 'branch': 'feat/fixture',
     'commit': '0123456789abcdef0123456789abcdef01234567', 'pr_url': None, 'calls': [c1, c2]}
json.dump(q, open(sys.argv[2], 'w', encoding='utf-8'), ensure_ascii=False)
EOF
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q3-send --kind irreversible --deadline 1765108600 \
    --code q-9xk4t --q-file "$TMP/q3.json" --asked-at 1765105000 || { bad question_add_irreversible "exit"; return; }
  local got want
  got="$(jget "$RFILE" '[(c["i"], c["sha256"], c["files"]) for c in l["questions"][0]["irreversible"]["calls"]]')"
  want="$("$PY" -c 'import json,sys; v={r["name"]: r for r in json.load(open(sys.argv[1]))["valid"]}; print([(1, v["bash-simple"]["sha256"], []), (2, v["mcp-hebrew-emoji"]["sha256"], [{"path": "/tmp/guy-loop-fixture/wt/scripts/send.sh", "sha256": "0df38310d81a19fe4ef65a8dc14d51738c9bbaa0e5b84b5e93d907cb45d1d06a"}])])' "$VEC")"
  [ "$got" = "$want" ] || { bad question_add_irreversible "calls $got"; return; }
  # Same hashes as the shared fixture ledger's q3-send.
  want="$(jget "$FIX" '[c["sha256"] for c in l["questions"][2]["irreversible"]["calls"]]')"
  got="$(jget "$RFILE" '[c["sha256"] for c in l["questions"][0]["irreversible"]["calls"]]')"
  [ "$got" = "$want" ] || { bad question_add_irreversible "fixture hashes $got"; return; }
  got="$("$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); q=l["questions"][0]; i=q["irreversible"]; print((q["qid"], q["code"], q["kind"], q["asked_at"], q["deadline"], q["status"], q["answer"], q["source"], q["answered_by"], q["written_by_session"], i["step"], i["branch"], i["commit"], i["pr_url"], i["expires_at"], i["q_file"] == sys.argv[2]))' "$RFILE" "$TMP/q3.json")"
  [ "$got" = "('q3-send', 'q-9xk4t', 'irreversible', 1765105000, 1765108600, 'open', None, None, None, None, 'send launch note', 'feat/fixture', '0123456789abcdef0123456789abcdef01234567', None, 1765191400, True)" ] \
    || { bad question_add_irreversible "fields $got"; return; }
  # A float in a call has no canonical form: refused, nothing written.
  printf '%s' '{"kind":"irreversible","title":"t","question":"q","deadline_minutes":60,"branch":"b","commit":"0123456","calls":[{"tool":"mcp__x__y","arguments":{"n":1.5}}]}' > "$TMP/qbad.json"
  local before
  before="$(sha "$RFILE")"
  if "$PY" "$LEDGER" question-add --run "$RUN" --qid q9 --kind irreversible --deadline 1 --q-file "$TMP/qbad.json" > /dev/null 2>&1; then
    bad question_add_irreversible "float call accepted"; return
  fi
  if "$PY" "$LEDGER" question-add --run "$RUN" --qid q8 --kind irreversible --deadline 1 > /dev/null 2>&1; then
    bad question_add_irreversible "irreversible without --q-file accepted"; return
  fi
  if "$PY" "$LEDGER" question-add --run "$RUN" --qid q3-send --kind question --deadline 1 > /dev/null 2>&1; then
    bad question_add_irreversible "duplicate qid accepted"; return
  fi
  [ "$(sha "$RFILE")" = "$before" ] || { bad question_add_irreversible "refused add changed the file"; return; }
  ok question_add_irreversible
}

t_question_add_set() {
  reset_state
  new_run || { bad question_add_set "init"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q2-arch --kind your_call --deadline 1765105600 \
    --batch b1 --asked-at 1765102000 || { bad question_add_set "add"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2-arch 'status="settled"' 'answer="B"' 'source="session"' \
    'answered_by="consultant"' 'label="consultant (Opus, retry)"' 'reason="no consultant answer"' \
    'basis="guess"' 'sources=["note.md"]' 'code="q-3n8pz"' 'irreversible.expires_at=5' 2>/dev/null \
    && { bad question_add_set "dotted key on a missing block accepted"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2-arch 'status="settled"' 'answer="B"' 'source="session"' \
    'answered_by="consultant"' 'label="consultant (Opus, retry)"' 'reason="no consultant answer"' \
    'basis="guess"' 'sources=["note.md"]' 'code="q-3n8pz"' || { bad question_add_set "set"; return; }
  local got
  got="$(jget "$RFILE" '(lambda q: (q["code"], q["batch"], q["asked_at"], q["status"], q["answer"], q["answered_by"], q["label"], q["reason"], q["basis"], q["sources"]))(l["questions"][0])')"
  [ "$got" = "('q-3n8pz', 'b1', 1765102000, 'settled', 'B', 'consultant', 'consultant (Opus, retry)', 'no consultant answer', 'guess', ['note.md'])" ] \
    || { bad question_add_set "$got"; return; }
  if "$PY" "$LEDGER" question-set --run "$RUN" --qid nope 'status="open"' > /dev/null 2>&1; then
    bad question_add_set "unknown qid accepted"; return
  fi
  if "$PY" "$LEDGER" question-set --run "$RUN" --qid q2-arch 'qid="other"' > /dev/null 2>&1; then
    bad question_add_set "qid rewrite accepted"; return
  fi
  ok question_add_set
}

t_canonical_vectors() {
  "$PY" - "$LEDGER" "$VEC" <<'EOF' || { bad canonical_vectors; return; }
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location('ledger_under_test', sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
v = json.load(open(sys.argv[2], encoding='utf-8'))
for row in v['valid']:
    b = m.canonical_bytes(row['call'])
    assert b.hex() == row['bytes_hex'], row['name']
    assert m.call_hash(row['call']) == row['sha256'], row['name']
for row in v['invalid']:
    try:
        m.call_hash(row['call'])
    except m.NotCanonical:
        continue
    raise AssertionError('accepted invalid vector ' + row['name'])
print('vectors: %d valid, %d invalid' % (len(v['valid']), len(v['invalid'])))
EOF
  ok canonical_vectors
}

t_never_writes_ran() {
  reset_state
  new_run || { bad never_writes_ran "init"; return; }
  printf '%s' '{"kind":"irreversible","title":"t","question":"q","deadline_minutes":60,"branch":"b","commit":"0123456","calls":[{"tool":"Bash","command":"echo hi"}]}' > "$TMP/q1.json"
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q1 --kind irreversible --deadline 2000000000 --q-file "$TMP/q1.json" \
    || { bad never_writes_ran "add"; return; }
  if "$PY" "$LEDGER" question-set --run "$RUN" --qid q1 'irreversible={"step":"t","branch":"b","commit":"0123456","pr_url":null,"expires_at":1,"q_file":"/tmp/q1.json","calls":[{"i":1,"sha256":"x","files":[],"ran":true}]}' > /dev/null 2>&1; then
    bad never_writes_ran "question-set wrote ran"; return
  fi
  if "$PY" "$LEDGER" set --run "$RUN" 'ran=true' > /dev/null 2>&1; then bad never_writes_ran "set wrote ran"; return; fi
  # A ran key planted in the file by hand is dropped by the next write.
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["questions"][0]["irreversible"]["calls"][0]["ran"]=True; json.dump(l, open(sys.argv[1],"w"))' "$RFILE"
  printf '%s\n' '{"code":"q-abcde","i":1,"at":1}' > "$STATE/$RUN.ran.jsonl"
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q1 'code="q-abcde"' || { bad never_writes_ran "set code"; return; }
  "$PY" "$LEDGER" progress --run "$RUN" --step s2 || { bad never_writes_ran "progress"; return; }
  "$PY" "$LEDGER" skip --run "$RUN" --text 'skipped a thing' || { bad never_writes_ran "skip"; return; }
  if grep -q '"ran"' "$RFILE"; then bad never_writes_ran "ran key in the ledger file"; return; fi
  # show derives it without writing it.
  [ "$("$PY" "$LEDGER" show --run "$RUN" | "$PY" -c 'import json,sys; print(json.load(sys.stdin)["questions"][0]["irreversible"]["calls"][0]["ran"])')" = True ] \
    || { bad never_writes_ran "show did not derive ran"; return; }
  if grep -q '"ran"' "$RFILE"; then bad never_writes_ran "show wrote ran"; return; fi
  ok never_writes_ran
}

t_outages() {
  reset_state
  new_run || { bad outages "init"; return; }
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb ask --error 'bridge down (queued)' || { bad outages "open 1"; return; }
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb ask --error 'bridge down (queued)' || { bad outages "open 2"; return; }
  local got
  got="$(jget "$RFILE" '[(o["verb"], o["error"], type(o["from"]).__name__, o["to"]) for o in l["outages"]]')"
  [ "$got" = "[('ask', 'bridge down (queued)', 'int', None)]" ] || { bad outages "after two opens: $got"; return; }
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb wait --error 'ssh: timed out' || { bad outages "open other"; return; }
  "$PY" "$LEDGER" outage-close --run "$RUN" || { bad outages "close"; return; }
  got="$(jget "$RFILE" '[(o["verb"], type(o["to"]).__name__, o["to"] >= o["from"]) for o in l["outages"]]')"
  [ "$got" = "[('ask', 'int', True), ('wait', 'int', True)]" ] || { bad outages "after close: $got"; return; }
  # A closed outage does not stop a new one with the same verb and error.
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb ask --error 'bridge down (queued)' || { bad outages "reopen"; return; }
  got="$(jget "$RFILE" '(len(l["outages"]), l["outages"][-1]["to"])')"
  [ "$got" = "(3, None)" ] || { bad outages "reopen: $got"; return; }
  ok outages
}

t_skip_and_lists() {
  reset_state
  new_run || { bad skip_and_lists "init"; return; }
  "$PY" "$LEDGER" skip --run "$RUN" --text 'deploy step: no answer' || { bad skip_and_lists "skip"; return; }
  "$PY" "$LEDGER" list-add --run "$RUN" --field still_to_do --text 'wire the docs' || { bad skip_and_lists "list-add"; return; }
  "$PY" "$LEDGER" list-add --run "$RUN" --field still_to_do --text 'second' || { bad skip_and_lists "list-add 2"; return; }
  "$PY" "$LEDGER" list-add --run "$RUN" --field warnings --text 'w1' || { bad skip_and_lists "list-add warnings"; return; }
  local got
  got="$(jget "$RFILE" '(l["skipped"], l["still_to_do"], l["warnings"])')"
  [ "$got" = "(['deploy step: no answer'], ['wire the docs', 'second'], ['w1'])" ] || { bad skip_and_lists "$got"; return; }
  if "$PY" "$LEDGER" list-add --run "$RUN" --field questions --text x > /dev/null 2>&1; then
    bad skip_and_lists "list-add on questions accepted"; return
  fi
  ok skip_and_lists
}

t_unknown_run() {
  reset_state
  if "$PY" "$LEDGER" progress --run run-20260101-0000-abcd --step x > /dev/null 2>&1; then
    bad unknown_run "progress on a missing ledger succeeded"; return
  fi
  [ ! -e "$STATE/run-20260101-0000-abcd.json" ] || { bad unknown_run "a ledger was created"; return; }
  ok unknown_run
}

t_fixture_sha
t_show_fixture
t_show_rejects_bad
t_init
t_progress_vs_set
t_question_add_irreversible
t_question_add_set
t_canonical_vectors
t_never_writes_ran
t_outages
t_skip_and_lists
t_unknown_run

echo "scripts tests: $PASS passed, $FAILED failed"
if [ "$FAILED" -ne 0 ]; then
  echo "failed:$FAILS" >&2
  exit 1
fi
