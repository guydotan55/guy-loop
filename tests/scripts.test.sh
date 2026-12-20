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
    --code q-9xk4t --q-file "$TMP/q3.json" --asked-at 1765105000 --expires-at 1765191400 \
    || { bad question_add_irreversible "exit"; return; }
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

# A Friday-afternoon irreversible ask: the ledger holds the daemon's expiry
# (24 h pushed out by the quiet window), never a bare asked_at + 24 h.
t_question_add_expires() {
  reset_state
  new_run || { bad question_add_expires "init"; return; }
  printf '%s' '{"kind":"irreversible","title":"t","question":"q","deadline_minutes":60,"branch":"b","commit":"0123456","calls":[{"tool":"Bash","command":"echo hi"}]}' > "$TMP/qe.json"
  local fri=1796994000            # Friday 15:00 in the quiet window's zone
  local daemon=$((fri + 185400))  # + 24 h + the 27.5 h window
  local before
  before="$(sha "$RFILE")"
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qe1 --kind irreversible --deadline $((fri + 3600)) \
    --q-file "$TMP/qe.json" --code q-abcde --asked-at "$fri" > /dev/null 2>&1 \
    && { bad question_add_expires "a code without --expires-at accepted"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qe1 --kind irreversible --deadline $((fri + 3600)) \
    --q-file "$TMP/qe.json" --code q-abcde --asked-at "$fri" --expires-at "$fri" > /dev/null 2>&1 \
    && { bad question_add_expires "an expiry at the ask time accepted"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qe9 --kind question --deadline 1 --expires-at "$daemon" > /dev/null 2>&1 \
    && { bad question_add_expires "--expires-at on a plain question accepted"; return; }
  [ "$(sha "$RFILE")" = "$before" ] || { bad question_add_expires "a refused add changed the file"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qe1 --kind irreversible --deadline $((fri + 3600)) \
    --q-file "$TMP/qe.json" --code q-abcde --asked-at "$fri" --expires-at "$daemon" \
    || { bad question_add_expires "add with the daemon's expiry"; return; }
  [ "$(jget "$RFILE" 'l["questions"][0]["irreversible"]["expires_at"]')" = "$daemon" ] \
    || { bad question_add_expires "expires_at $(jget "$RFILE" 'l["questions"][0]["irreversible"]["expires_at"]')"; return; }
  # An outage ask (no code yet) may leave it out; the code's lookup value replaces it later.
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qe2 --kind irreversible --deadline $((fri + 3600)) \
    --q-file "$TMP/qe.json" --asked-at "$fri" || { bad question_add_expires "outage add"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid qe2 'code="q-fghjk"' "irreversible.expires_at=$daemon" \
    || { bad question_add_expires "refresh"; return; }
  [ "$(jget "$RFILE" '(l["questions"][1]["code"], l["questions"][1]["irreversible"]["expires_at"])')" = "('q-fghjk', $daemon)" ] \
    || { bad question_add_expires "refreshed: $(jget "$RFILE" 'l["questions"][1]')"; return; }
  ok question_add_expires
}

# q.json files: every entry needs a sha256 (the daemon refuses one without);
# the step's top-level files apply to every call, as the daemon reads them.
t_question_add_files() {
  reset_state
  new_run || { bad question_add_files "init"; return; }
  local s1=1111111111111111111111111111111111111111111111111111111111111111
  local s2=2222222222222222222222222222222222222222222222222222222222222222
  printf '%s' "{\"kind\":\"irreversible\",\"title\":\"t\",\"question\":\"q\",\"deadline_minutes\":60,\"branch\":\"b\",\"commit\":\"0123456\",\"files\":[{\"path\":\"/tmp/gl-top.sh\",\"sha256\":\"$s1\"}],\"calls\":[{\"tool\":\"Bash\",\"command\":\"sh /tmp/gl-top.sh\"},{\"tool\":\"Bash\",\"command\":\"sh /tmp/gl-two.sh\",\"files\":[{\"path\":\"/tmp/gl-two.sh\",\"sha256\":\"$s2\"},{\"path\":\"/tmp/gl-top.sh\",\"sha256\":\"$s1\"}]}]}" > "$TMP/qf.json"
  "$PY" "$LEDGER" question-add --run "$RUN" --qid qf1 --kind irreversible --deadline 1 --q-file "$TMP/qf.json" \
    || { bad question_add_files "add"; return; }
  local got
  got="$(jget "$RFILE" '[[(f["path"], f["sha256"][:1]) for f in c["files"]] for c in l["questions"][0]["irreversible"]["calls"]]')"
  [ "$got" = "[[('/tmp/gl-top.sh', '1')], [('/tmp/gl-two.sh', '2'), ('/tmp/gl-top.sh', '1')]]" ] \
    || { bad question_add_files "folded files: $got"; return; }
  printf 'echo hi\n' > "$TMP/gl-nosha.sh"
  local before q
  before="$(sha "$RFILE")"
  for q in "{\"path\":\"$TMP/gl-nosha.sh\"}" "{\"path\":\"/tmp/gl-x.sh\",\"sha256\":\"$s1\",\"mode\":\"x\"}"; do
    printf '%s' "{\"kind\":\"irreversible\",\"title\":\"t\",\"question\":\"q\",\"deadline_minutes\":60,\"branch\":\"b\",\"commit\":\"0123456\",\"calls\":[{\"tool\":\"Bash\",\"command\":\"sh x\",\"files\":[$q]}]}" > "$TMP/qf2.json"
    "$PY" "$LEDGER" question-add --run "$RUN" --qid qf2 --kind irreversible --deadline 1 --q-file "$TMP/qf2.json" > /dev/null 2>&1 \
      && { bad question_add_files "accepted the file entry $q"; return; }
    printf '%s' "{\"kind\":\"irreversible\",\"title\":\"t\",\"question\":\"q\",\"deadline_minutes\":60,\"branch\":\"b\",\"commit\":\"0123456\",\"files\":[$q],\"calls\":[{\"tool\":\"Bash\",\"command\":\"sh x\"}]}" > "$TMP/qf2.json"
    "$PY" "$LEDGER" question-add --run "$RUN" --qid qf2 --kind irreversible --deadline 1 --q-file "$TMP/qf2.json" > /dev/null 2>&1 \
      && { bad question_add_files "accepted the top-level file entry $q"; return; }
  done
  [ "$(sha "$RFILE")" = "$before" ] || { bad question_add_files "a refused add changed the file"; return; }
  ok question_add_files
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
t_question_add_expires
t_question_add_files
t_canonical_vectors
t_never_writes_ran
t_outages
t_skip_and_lists
t_unknown_run

# privacy-alert-add appends one object; the same object twice is kept once.
t_privacy_alert_add() {
  reset_state
  new_run || { bad privacy_alert_add "init"; return; }
  local a='{"term_sha256":"aa11","commit":"c0ffee"}'
  "$PY" "$LEDGER" privacy-alert-add --run "$RUN" --json "$a" || { bad privacy_alert_add "add 1"; return; }
  "$PY" "$LEDGER" privacy-alert-add --run "$RUN" --json "$a" || { bad privacy_alert_add "add again"; return; }
  "$PY" "$LEDGER" privacy-alert-add --run "$RUN" --json '{"term_sha256":"bb22","commit":"c0ffee"}' || { bad privacy_alert_add "add 2"; return; }
  local got
  got="$(jget "$RFILE" 'l["privacy_alerts"]')"
  [ "$got" = "[{'term_sha256': 'aa11', 'commit': 'c0ffee'}, {'term_sha256': 'bb22', 'commit': 'c0ffee'}]" ] \
    || { bad privacy_alert_add "$got"; return; }
  local bad_json
  for bad_json in '["x"]' 'not json' '{"ran":true}'; do
    if "$PY" "$LEDGER" privacy-alert-add --run "$RUN" --json "$bad_json" > /dev/null 2>&1; then
      bad privacy_alert_add "accepted $bad_json"; return
    fi
  done
  ok privacy_alert_add
}

t_privacy_alert_add

# Question codes are stored lowercase (ASCII only) and show folds both sides of
# the ran check, so an older ledger holding an uppercase code still matches.
t_code_fold() {
  reset_state
  new_run || { bad code_fold "init"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q1 --kind your_call --deadline 1765105600 \
    --code Q-ABCDE || { bad code_fold "add"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q2 --kind your_call --deadline 1765105600 \
    || { bad code_fold "add q2"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2 'code="Q-AbCdE"' || { bad code_fold "set"; return; }
  local got
  got="$(jget "$RFILE" '[q["code"] for q in l["questions"]]')"
  [ "$got" = "['q-abcde', 'q-abcde']" ] || { bad code_fold "stored $got"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2 'code=null' || { bad code_fold "set null"; return; }
  got="$(jget "$RFILE" 'l["questions"][1]["code"]')"
  [ "$got" = None ] || { bad code_fold "null became $got"; return; }
  # A non-ASCII look-alike (U+212A KELVIN SIGN) is stored unchanged, never folded.
  local kel
  kel="$("$PY" -c 'print("Q-MFK9E")')"
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q3 --kind your_call --deadline 1765105600 \
    --code "$kel" || { bad code_fold "add non-ascii"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2 "code=\"$kel\"" || { bad code_fold "set non-ascii"; return; }
  got="$(jget "$RFILE" '[q["code"] == "Q-MFK9E" for q in l["questions"][1:]]')"
  [ "$got" = '[True, True]' ] || { bad code_fold "non-ascii changed: $got"; return; }
  # An old ledger whose irreversible question is stored uppercase still loads,
  # and a lowercase ran line marks its call ran.
  mkdir -p "$STATE"
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["questions"][2]["code"]="Q-9XK4T"; json.dump(l, open(sys.argv[2],"w"))' \
    "$FIX" "$STATE/$FIX_RUN.json"
  printf '%s\n' '{"code":"q-9xk4t","i":1,"at":1765106000}' > "$STATE/$FIX_RUN.ran.jsonl"
  "$PY" "$LEDGER" show --run "$FIX_RUN" > "$TMP/show.json" || { bad code_fold "show old ledger"; return; }
  got="$(jget "$TMP/show.json" '[c["ran"] for c in l["questions"][2]["irreversible"]["calls"]]')"
  [ "$got" = '[True, False]' ] || { bad code_fold "ran on uppercase ledger: $got"; return; }
  # show never rewrites the stored code.
  got="$(jget "$STATE/$FIX_RUN.json" 'l["questions"][2]["code"]')"
  [ "$got" = Q-9XK4T ] || { bad code_fold "show rewrote the code: $got"; return; }
  # A stored code with a non-ASCII look-alike never matches the ASCII ran line.
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["questions"][2]["code"]="q-9xK4t"; json.dump(l, open(sys.argv[1],"w"))' \
    "$STATE/$FIX_RUN.json"
  "$PY" "$LEDGER" show --run "$FIX_RUN" > "$TMP/show.json" || { bad code_fold "show non-ascii"; return; }
  got="$(jget "$TMP/show.json" '[c["ran"] for c in l["questions"][2]["irreversible"]["calls"]]')"
  [ "$got" = '[False, False]' ] || { bad code_fold "non-ascii matched: $got"; return; }
  ok code_fold
}

t_code_fold

# ---------------------------------------------------------------------------
# scripts/privacy-scan.py (plan task G2). Temp git repos with a local bare remote.
# Every "private-looking" value here is fake; the two that would trip the repo's
# hygiene grep are built by concatenation so this file never matches it either.

PS="$ROOT/scripts/privacy-scan.py"
ALLOUT="$TMP/ps-all-output"
: > "$ALLOUT"
export GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1
: > "$GIT_CONFIG_GLOBAL"
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.com
export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.com

T_WORD='fake-secret-term-42'                      # a line of the terms file
T_PHONE='+15550000000'                            # a line of the terms file
T_SESS='0f0f0f0f-1111-4222-8333-444455556666'     # consultant source: a session id
T_MEM='fake-memory-note.md'                       # consultant source: a memory basename
T_MEMPATH='/tmp/fake-memory-dir/other-fake-note.md'
T_MEMBASE='other-fake-note.md'                    # basename of the source above
P_HOME='/Us''ers/'                                # shape pattern names as the script prints them
P_JID='@s.whats''app.net'
HOMEP="${P_HOME}x/y"
JIDL="123${P_JID}"
PRIV='/Us''ers/|@g\.us|@s\.whats''app\.net|97''2[0-9]{9}|What''sApp|Her''mes|mbp-ser''ver'

TERMS="$TMP/privacy-terms.txt"
printf '%s\n' "$T_WORD" '' "$T_PHONE" > "$TERMS"
PSLEDGER="$TMP/ps-ledger.json"
T_ITEM='fake-backlog-item-77'                     # consultant source: a backlog item id
T_REPO='scripts/fake-tool.py'                     # consultant source repo:<path>:<line>, public
T_WRITER='sess-fixture-1'                         # the fixture's written_by_session
# Consultant sources as the seat writes them: recall:<id>, memory:<file>.md,
# item:<id>, repo:<path>:<line> (repo entries are public, never terms).
"$PY" - "$FIX" "$PSLEDGER" "$T_SESS" "$T_MEM" "$T_MEMPATH" "$T_ITEM" "$T_REPO" <<'EOF'
import json, sys
l = json.load(open(sys.argv[1], encoding='utf-8'))
l['questions'][1]['sources'] = ['recall:' + sys.argv[3], 'memory:' + sys.argv[4],
                                'item:' + sys.argv[6], 'repo:' + sys.argv[7] + ':12']
l['questions'][0]['answered_by'] = 'consultant'
l['questions'][0]['sources'] = ['memory:' + sys.argv[5]]
json.dump(l, open(sys.argv[2], 'w', encoding='utf-8'))
EOF

th() { "$PY" -c 'import hashlib,sys; print(hashlib.sha256(sys.argv[1].encode()).hexdigest())' "$1"; }

# ps_repo NAME [BRANCH]: a work repo W with a bare origin O; main pushed, BRANCH checked out.
ps_repo() {
  local d="$TMP/ps/$1"
  rm -rf "$d"
  mkdir -p "$d"
  O="$d/origin.git"
  W="$d/work"
  git init -q --bare "$O"
  git init -q -b main "$W"
  printf 'base\n' > "$W/README"
  git -C "$W" add README && git -C "$W" commit -qm 'base'
  git -C "$W" remote add origin "$O"
  git -C "$W" push -q origin main 2>/dev/null
  git -C "$W" checkout -qb "${2:-feat/x}"
}

# ps_commit FILE TEXT MSG: append a line and commit it.
ps_commit() {
  printf '%s\n' "$2" >> "$W/$1"
  git -C "$W" add -- "$1" && git -C "$W" commit -qm "$3"
}

# psrun ARGS...: run privacy-scan.py inside W; stdout in $TMP/ps.out, stderr in $TMP/ps.err.
psrun() {
  local rc
  (cd "$W" && "$PY" "$PS" "$@") > "$TMP/ps.out" 2> "$TMP/ps.err"
  rc=$?
  cat "$TMP/ps.out" "$TMP/ps.err" >> "$ALLOUT"
  return "$rc"
}

# A planted session id, a memory basename and a terms-file term are redacted before the push.
t_ps_fix_redacts() {
  ps_repo redact
  ps_commit notes.md "session $T_SESS and $T_WORD here" 'add notes'
  ps_commit notes.md "see $T_MEM and $T_MEMBASE" 'more notes'
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_fix_redacts "scan exit $rc (want 1)"; return; }
  local got want
  got="$(jget "$TMP/ps.out" 'sorted(set(h["term_sha256"] for h in l["exact"] if h["where"] == "diff"))')"
  want="$("$PY" -c 'import sys; print(sorted(set(sys.argv[1:])))' "$(th "$T_SESS")" "$(th "$T_WORD")" "$(th "$T_MEM")" "$(th "$T_MEMBASE")")"
  [ "$got" = "$want" ] || { bad ps_fix_redacts "exact hashes $got"; return; }
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'notes'
  rc=$?
  [ "$rc" -eq 0 ] || { bad ps_fix_redacts "fix exit $rc (want 0): $(cat "$TMP/ps.err")"; return; }
  grep -q '<redacted>' "$W/notes.md" || { bad ps_fix_redacts "no <redacted> in the file"; return; }
  if grep -qF -e "$T_SESS" -e "$T_WORD" -e "$T_MEM" -e "$T_MEMBASE" "$W/notes.md"; then bad ps_fix_redacts "term left in the file"; return; fi
  [ "$(git -C "$W" rev-list --count main..HEAD)" = 1 ] || { bad ps_fix_redacts "not squashed to one commit"; return; }
  [ "$(git -C "$W" log -1 --format=%s)" = notes ] || { bad ps_fix_redacts "commit message"; return; }
  [ -z "$(git -C "$W" status --porcelain --untracked-files=no)" ] || { bad ps_fix_redacts "work tree left dirty"; return; }
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_fix_redacts "push"; return; }
  if git -C "$W" log -p origin/feat/x | grep -qF -e "$T_SESS" -e "$T_WORD" -e "$T_MEM" -e "$T_MEMBASE"; then
    bad ps_fix_redacts "term in pushed history"; return
  fi
  ok ps_fix_redacts
}

# A home path is a shape hit: reported, never changed.
t_ps_shape_not_changed() {
  ps_repo shape
  ps_commit paths.txt "lives at $HOMEP" 'add path'
  ps_commit paths.txt "secret $T_WORD" 'add term'
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local got
  got="$(jget "$TMP/ps.out" '[(h["pattern"], h["where"], h["excerpt"]) for h in l["shape"]]')"
  [ "$got" = "[('$P_HOME', 'diff', 'lives at $HOMEP')]" ] || { bad ps_shape_not_changed "shape hits: $got"; return; }
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'paths' \
    || { bad ps_shape_not_changed "fix exit"; return; }
  grep -qxF "lives at $HOMEP" "$W/paths.txt" || { bad ps_shape_not_changed "the shape line was changed"; return; }
  ok ps_shape_not_changed
}

# A term in an early commit, removed by hand later, is still caught and gone after the push.
t_ps_early_commit() {
  ps_repo early
  ps_commit a.txt "token $T_WORD" 'first'
  local first rc
  first="$(git -C "$W" rev-parse HEAD)"
  printf 'token gone\n' > "$W/a.txt"
  git -C "$W" commit -qam 'second'
  if git -C "$W" diff main HEAD | grep -qF "$T_WORD"; then bad ps_early_commit "setup: net diff has the term"; return; fi
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  rc=$?
  [ "$rc" -eq 1 ] || { bad ps_early_commit "scan exit $rc (want 1)"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["commit"], h["where"]) for h in l["exact"]]')" = "[('$first', 'diff')]" ] \
    || { bad ps_early_commit "hits $(cat "$TMP/ps.out")"; return; }
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'token' || { bad ps_early_commit "fix exit"; return; }
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_early_commit "push"; return; }
  if git -C "$W" log -p origin/feat/x | grep -qF "$T_WORD"; then bad ps_early_commit "term in git log -p origin/feat/x"; return; fi
  ok ps_early_commit
}

# A term in a commit message is caught and the squash message replaces it.
t_ps_commit_message() {
  ps_repo msg
  ps_commit b.txt 'clean line' "fix for $T_PHONE"
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_commit_message "scan exit $rc (want 1)"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["term_sha256"], h["where"]) for h in l["exact"]]')" = "[('$(th "$T_PHONE")', 'message')]" ] \
    || { bad ps_commit_message "hits $(cat "$TMP/ps.out")"; return; }
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'clean fix' || { bad ps_commit_message "fix exit"; return; }
  if git -C "$W" log --format=%B main..HEAD | grep -qF "$T_PHONE"; then bad ps_commit_message "term left in a message"; return; fi
  ok ps_commit_message
}

# After a push the squash goes onto origin/<branch> and the next push needs no force.
t_ps_after_push() {
  ps_repo pushed
  ps_commit c.txt 'clean one' 'one'
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_after_push "first push"; return; }
  local pushed
  pushed="$(git -C "$W" rev-parse origin/feat/x)"
  ps_commit c.txt "leak $T_WORD" 'two'
  ps_commit c.txt 'three' 'three'
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'two and three' \
    || { bad ps_after_push "fix exit: $(cat "$TMP/ps.err")"; return; }
  [ "$(git -C "$W" rev-parse HEAD^)" = "$pushed" ] || { bad ps_after_push "squash base is not origin/feat/x"; return; }
  [ "$(git -C "$W" rev-list --count origin/feat/x..HEAD)" = 1 ] || { bad ps_after_push "not one new commit"; return; }
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_after_push "plain push refused"; return; }
  if git -C "$W" log -p origin/feat/x | grep -qF "$T_WORD"; then bad ps_after_push "term pushed"; return; fi
  ok ps_after_push
}

# A term only in already-pushed history is reported for <base>..origin/<branch>.
t_ps_pushed_history() {
  ps_repo history
  ps_commit d.txt "old $T_WORD" 'old'
  local leaked rc
  leaked="$(git -C "$W" rev-parse HEAD)"
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_pushed_history "push"; return; }
  ps_commit d.txt 'new clean line' 'new'
  psrun scan --base origin/feat/x --terms "$TERMS" --ledger "$PSLEDGER"
  rc=$?
  [ "$rc" -eq 0 ] || { bad ps_pushed_history "unpushed range exit $rc: $(cat "$TMP/ps.out")"; return; }
  psrun scan --base main --upto origin/feat/x --terms "$TERMS" --ledger "$PSLEDGER"
  rc=$?
  [ "$rc" -eq 1 ] || { bad ps_pushed_history "pushed range exit $rc (want 1)"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["term_sha256"], h["commit"], h["where"]) for h in l["exact"]]')" = "[('$(th "$T_WORD")', '$leaked', 'diff')]" ] \
    || { bad ps_pushed_history "hits $(cat "$TMP/ps.out")"; return; }
  ok ps_pushed_history
}

# A missing or unreadable terms file → exit 4, "terms file missing", for every verb.
t_ps_missing_terms() {
  ps_repo missing
  ps_commit e.txt 'x' 'x'
  printf 'body\n' > "$TMP/pr.txt"
  local v rc
  for v in scan fix text; do
    case "$v" in
      scan) psrun scan --base main --terms "$TMP/no-such-file" --ledger "$PSLEDGER" ;;
      fix) psrun fix --base main --terms "$TMP/no-such-file" --ledger "$PSLEDGER" --message m ;;
      text) psrun text --file "$TMP/pr.txt" --terms "$TMP/no-such-file" --ledger "$PSLEDGER" ;;
    esac
    rc=$?
    [ "$rc" -eq 4 ] || { bad ps_missing_terms "$v exit $rc (want 4)"; return; }
    grep -q 'terms file missing' "$TMP/ps.err" || { bad ps_missing_terms "$v message"; return; }
  done
  psrun scan --base main --terms "$TMP" --ledger "$PSLEDGER"
  rc=$?
  [ "$rc" -eq 4 ] || { bad ps_missing_terms "unreadable (a folder) exit $rc"; return; }
  [ "$(git -C "$W" rev-list --count main..HEAD)" = 1 ] || { bad ps_missing_terms "fix changed history"; return; }
  ok ps_missing_terms
}

# visibility: only a clear PRIVATE answer is private; any error or odd answer is public.
t_ps_visibility() {
  local b got
  for b in fail garbage public private; do mkdir -p "$TMP/bin-$b"; done
  printf '#!/bin/sh\necho "no git remotes" >&2\nexit 1\n' > "$TMP/bin-fail/gh"
  printf '#!/bin/sh\necho "not json"\n' > "$TMP/bin-garbage/gh"
  printf '#!/bin/sh\necho %s\n' "'{\"visibility\":\"PUBLIC\"}'" > "$TMP/bin-public/gh"
  printf '#!/bin/sh\necho %s\n' "'{\"visibility\":\"PRIVATE\"}'" > "$TMP/bin-private/gh"
  chmod +x "$TMP"/bin-*/gh
  for b in fail garbage public private; do
    got="$(cd "$TMP" && PATH="$TMP/bin-$b:$PATH" "$PY" "$PS" visibility)" || { bad ps_visibility "$b exit $?"; return; }
    case "$b" in private) [ "$got" = private ] ;; *) [ "$got" = public ] ;; esac \
      || { bad ps_visibility "$b gave $got"; return; }
  done
  ok ps_visibility
}

# A term in the branch name is reported (where: branch).
t_ps_branch_name() {
  ps_repo branch "feat/$T_WORD"
  ps_commit f.txt 'clean' 'clean'
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_branch_name "scan exit $rc (want 1)"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["term_sha256"], h["commit"], h["where"]) for h in l["exact"]]')" = "[('$(th "$T_WORD")', None, 'branch')]" ] \
    || { bad ps_branch_name "hits $(cat "$TMP/ps.out")"; return; }
  ok ps_branch_name
}

# PR text: exact and shape hits in a file; a clean file exits 0.
t_ps_text() {
  ps_repo text
  printf 'Title\n\nAsked %s about it.\nSee %s\n' "$T_SESS" "$HOMEP" > "$TMP/pr.txt"
  psrun text --file "$TMP/pr.txt" --terms "$TERMS" --ledger "$PSLEDGER"
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_text "dirty text exit $rc (want 1)"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["term_sha256"], h["commit"], h["where"]) for h in l["exact"]]')" = "[('$(th "$T_SESS")', None, 'text')]" ] \
    || { bad ps_text "hits $(cat "$TMP/ps.out")"; return; }
  [ "$(jget "$TMP/ps.out" 'sorted(set(h["pattern"] for h in l["shape"]))')" = "['$P_HOME', 'UUID-like']" ] \
    || { bad ps_text "shape $(cat "$TMP/ps.out")"; return; }
  printf 'A clean title\n\nNothing here.\n' > "$TMP/pr.txt"
  psrun text --file "$TMP/pr.txt" --terms "$TERMS" --ledger "$PSLEDGER" || { bad ps_text "clean text exit $?"; return; }
  ok ps_text
}

# The concatenated shape regexes still match, and scripts/ stays clean for the hygiene grep.
t_ps_shape_patterns() {
  ps_repo patterns
  ps_commit g.txt "$HOMEP" 'path'
  ps_commit g.txt "$JIDL" 'jid'
  ps_commit g.txt "call $T_PHONE now" 'phone'
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local got
  got="$(jget "$TMP/ps.out" 'sorted(set(h["pattern"] for h in l["shape"]))')"
  [ "$got" = "['$P_HOME', '$P_JID', 'phone-like']" ] || { bad ps_shape_patterns "patterns $got"; return; }
  # The phone excerpt carries <redacted>, never the term itself.
  jget "$TMP/ps.out" '[h["excerpt"] for h in l["shape"] if h["pattern"] == "phone-like"]' | grep -qF '<redacted>' \
    || { bad ps_shape_patterns "phone excerpt not redacted"; return; }
  [ -z "$(git -C "$ROOT" grep -nE "$PRIV" -- scripts/)" ] || { bad ps_shape_patterns "hygiene grep hits in scripts/"; return; }
  ok ps_shape_patterns
}

# No output of any privacy-scan run above contained a term (run last).
t_ps_output_never_has_term() {
  [ -s "$ALLOUT" ] || { bad ps_output_never_has_term "no output recorded"; return; }
  local t
  for t in "$T_WORD" "$T_PHONE" "$T_SESS" "$T_MEM" "$T_MEMBASE" "$T_ITEM" "$T_WRITER"; do
    if grep -qF -- "$t" "$ALLOUT"; then bad ps_output_never_has_term "a term appeared in the output"; return; fi
  done
  ok ps_output_never_has_term
}

t_ps_fix_redacts
t_ps_shape_not_changed
t_ps_early_commit
t_ps_commit_message
t_ps_after_push
t_ps_pushed_history
t_ps_missing_terms
t_ps_visibility
t_ps_branch_name
t_ps_text
t_ps_shape_patterns
# A new file whose non-ASCII name holds a term is an exact hit (no quoted path).
t_ps_nonascii_name() {
  ps_repo nonascii
  local term='café-secret-9' terms="$TMP/terms-nonascii.txt"
  printf '%s\n' "$term" > "$terms"
  printf 'clean\n' > "$W/$term.txt"
  git -C "$W" add -- "$term.txt" && git -C "$W" commit -qm 'add file'
  psrun scan --base main --terms "$terms" --ledger "$PSLEDGER"
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_nonascii_name "scan exit $rc (want 1): $(cat "$TMP/ps.out")"; return; }
  [ "$(jget "$TMP/ps.out" '[(h["term_sha256"], h["where"]) for h in l["exact"]]')" = "[('$(th "$term")', 'diff')]" ] \
    || { bad ps_nonascii_name "hits $(cat "$TMP/ps.out")"; return; }
  ok ps_nonascii_name
}

# Every git call has a timeout: a hung git ends the scan with exit 3.
t_ps_git_timeout() {
  ps_repo timeout
  mkdir -p "$TMP/bin-slowgit"
  printf '#!/bin/sh\nexec sleep 30\n' > "$TMP/bin-slowgit/git"
  chmod +x "$TMP/bin-slowgit/git"
  (cd "$W" && PATH="$TMP/bin-slowgit:$PATH" PRIVACY_SCAN_GIT_TIMEOUT=1 \
    "$PY" "$PS" scan --base main --terms "$TERMS" --ledger "$PSLEDGER") > "$TMP/ps.out" 2> "$TMP/ps.err"
  local rc=$?
  [ "$rc" -eq 3 ] || { bad ps_git_timeout "exit $rc (want 3): $(cat "$TMP/ps.err")"; return; }
  grep -qF 'timed out' "$TMP/ps.err" || { bad ps_git_timeout "stderr: $(cat "$TMP/ps.err")"; return; }
  ok ps_git_timeout
}

# A file with NUL bytes is never rewritten: reported unfixable, fix exits 1.
t_ps_fix_nul() {
  ps_repo nul
  printf 'bin\000ary %s\n' "$T_WORD" > "$W/blob.bin"
  git -C "$W" add blob.bin && git -C "$W" commit -qm 'blob'
  local before
  before="$(sha "$W/blob.bin")"
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'blob'
  local rc=$?
  [ "$rc" -eq 1 ] || { bad ps_fix_nul "fix exit $rc (want 1): $(cat "$TMP/ps.err")"; return; }
  [ "$(sha "$W/blob.bin")" = "$before" ] || { bad ps_fix_nul "the binary file was rewritten"; return; }
  [ "$(jget "$TMP/ps.out" '[(u["term_sha256"], u["files"]) for u in l["unfixable"]]')" = "[('$(th "$T_WORD")', ['blob.bin'])]" ] \
    || { bad ps_fix_nul "unfixable: $(cat "$TMP/ps.out")"; return; }
  ok ps_fix_nul
}

# A tracked symlink is never followed: the file it points at is left alone.
t_ps_fix_symlink() {
  ps_repo symlink
  printf 'outside %s\n' "$T_WORD" > "$TMP/ps-outside.txt"
  ln -s "$TMP/ps-outside.txt" "$W/link.txt"
  git -C "$W" add link.txt && git -C "$W" commit -qm 'link'
  ps_commit notes.md "plain $T_WORD" 'notes'
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'notes'
  grep -qF "$T_WORD" "$TMP/ps-outside.txt" || { bad ps_fix_symlink "followed the symlink"; return; }
  [ -L "$W/link.txt" ] || { bad ps_fix_symlink "the link was replaced"; return; }
  if grep -qF "$T_WORD" "$W/notes.md"; then bad ps_fix_symlink "the plain file was not fixed"; return; fi
  ok ps_fix_symlink
}

# Terms under 3 characters are skipped (file and ledger); only their count is reported.
t_ps_short_terms() {
  ps_repo short
  local terms="$TMP/terms-short.txt" led="$TMP/ps-ledger-short.json"
  printf '%s\n' 'ab' 'x' "$T_WORD" > "$terms"
  "$PY" - "$PSLEDGER" "$led" <<'PYEOF'
import json, sys
l = json.load(open(sys.argv[1], encoding='utf-8'))
l['questions'][1]['sources'] = ['zz']
json.dump(l, open(sys.argv[2], 'w', encoding='utf-8'))
PYEOF
  ps_commit s.txt 'ab x zz' 'short'
  psrun scan --base main --terms "$terms" --ledger "$led"
  local rc=$?
  [ "$rc" -eq 0 ] || { bad ps_short_terms "scan exit $rc (want 0): $(cat "$TMP/ps.out")"; return; }
  grep -qF 'skipped 3 terms shorter than 3 characters' "$TMP/ps.err" || { bad ps_short_terms "stderr: $(cat "$TMP/ps.err")"; return; }
  [ "$(jget "$TMP/ps.out" 'l["short_terms_skipped"]')" = 3 ] || { bad ps_short_terms "count: $(cat "$TMP/ps.out")"; return; }
  ps_commit s.txt "long $T_WORD" 'long'
  psrun scan --base main --terms "$terms" --ledger "$led"
  rc=$?
  [ "$rc" -eq 1 ] || { bad ps_short_terms "a long term is still an exact hit (exit $rc)"; return; }
  ok ps_short_terms
}

# Prefixed consultant sources: the bare value is the term; repo: entries never
# are; the writing session id is one.
t_ps_ledger_terms() {
  ps_repo lterms
  ps_commit l.txt "uses $T_REPO line 12, repo: and recall: words" 'public path'
  ps_commit l.txt "item $T_ITEM" 'item'
  ps_commit l.txt "by $T_WRITER" 'writer'
  psrun scan --base main --terms "$TERMS" --ledger "$PSLEDGER"
  local rc=$? got want
  [ "$rc" -eq 1 ] || { bad ps_ledger_terms "scan exit $rc (want 1)"; return; }
  got="$(jget "$TMP/ps.out" 'sorted(set(h["term_sha256"] for h in l["exact"]))')"
  want="$("$PY" -c 'import sys; print(sorted(set(sys.argv[1:])))' "$(th "$T_ITEM")" "$(th "$T_WRITER")")"
  [ "$got" = "$want" ] || { bad ps_ledger_terms "exact hashes $got"; return; }
  ok ps_ledger_terms
}

# The base moved on after the branch point: the squash goes onto the merge
# base, so the clean commit never reverts the base's newer work.
t_ps_fix_base_moved() {
  ps_repo moved
  ps_commit notes.md "leak $T_WORD" 'notes'
  local bp
  bp="$(git -C "$W" merge-base main HEAD)"
  git -C "$W" checkout -q main
  ps_commit other.txt 'other work landed on main' 'other'
  git -C "$W" checkout -q feat/x
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'clean'
  local rc=$?
  [ "$rc" -eq 0 ] || { bad ps_fix_base_moved "fix exit $rc: $(cat "$TMP/ps.err")"; return; }
  [ "$(git -C "$W" rev-parse HEAD^)" = "$bp" ] || { bad ps_fix_base_moved "squashed onto $(git -C "$W" rev-parse HEAD^), not the merge base"; return; }
  [ "$(jget "$TMP/ps.out" 'l["squash_base"]')" = "$bp" ] || { bad ps_fix_base_moved "squash_base $(cat "$TMP/ps.out")"; return; }
  [ "$(git -C "$W" diff --name-status main...HEAD)" = "$(printf 'A\tnotes.md')" ] \
    || { bad ps_fix_base_moved "branch changes: $(git -C "$W" diff --name-status main...HEAD)"; return; }
  ok ps_fix_base_moved
}

# origin/<branch> exists but is not an ancestor of HEAD: refused, history untouched.
t_ps_fix_remote_diverged() {
  ps_repo diverged
  ps_commit r.txt 'one' 'one'
  git -C "$W" push -q origin feat/x 2>/dev/null || { bad ps_fix_remote_diverged "push"; return; }
  printf 'leak %s\n' "$T_WORD" >> "$W/r.txt"
  git -C "$W" commit -q --amend -am 'one again'
  local head
  head="$(git -C "$W" rev-parse HEAD)"
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'clean'
  local rc=$?
  [ "$rc" -eq 3 ] || { bad ps_fix_remote_diverged "fix exit $rc (want 3)"; return; }
  [ "$(git -C "$W" rev-parse HEAD)" = "$head" ] || { bad ps_fix_remote_diverged "history changed"; return; }
  grep -qF "$T_WORD" "$W/r.txt" || { bad ps_fix_remote_diverged "file rewritten"; return; }
  ok ps_fix_remote_diverged
}

# fix rewrites only the files the branch changed; a term already in the base stays.
t_ps_fix_branch_files_only() {
  ps_repo onlybranch
  git -C "$W" checkout -q main
  ps_commit old.txt "base text $T_WORD" 'old'
  git -C "$W" checkout -q -B feat/x main
  ps_commit new.txt "branch text $T_WORD" 'new'
  psrun fix --base main --terms "$TERMS" --ledger "$PSLEDGER" --message 'new'
  local rc=$?
  [ "$rc" -eq 0 ] || { bad ps_fix_branch_files_only "fix exit $rc: $(cat "$TMP/ps.err")"; return; }
  grep -qxF "base text $T_WORD" "$W/old.txt" || { bad ps_fix_branch_files_only "a base file was rewritten"; return; }
  if grep -qF "$T_WORD" "$W/new.txt"; then bad ps_fix_branch_files_only "the branch file was not fixed"; return; fi
  [ "$(git -C "$W" diff --name-only main HEAD)" = new.txt ] \
    || { bad ps_fix_branch_files_only "changed: $(git -C "$W" diff --name-only main HEAD)"; return; }
  ok ps_fix_branch_files_only
}

# Hex fields (commit, squash_base) are printed whole even when a term is part of them.
t_ps_hex_fields() {
  ps_repo hex
  local main_sha leak terms="$TMP/terms-hex.txt"
  main_sha="$(git -C "$W" rev-parse main)"
  ps_commit x.txt "leak $T_WORD" 'leak'
  leak="$(git -C "$W" rev-parse HEAD)"
  printf '%s\n' "$T_WORD" "${leak:0:12}" "${main_sha:0:12}" > "$terms"
  psrun scan --base main --terms "$terms" --ledger "$PSLEDGER"
  [ "$(jget "$TMP/ps.out" '[h["commit"] for h in l["exact"]]')" = "['$leak']" ] \
    || { bad ps_hex_fields "scan commit: $(cat "$TMP/ps.out")"; return; }
  psrun fix --base main --terms "$terms" --ledger "$PSLEDGER" --message 'clean' \
    || { bad ps_hex_fields "fix exit: $(cat "$TMP/ps.err")"; return; }
  [ "$(jget "$TMP/ps.out" 'l["squash_base"]')" = "$main_sha" ] || { bad ps_hex_fields "squash_base: $(cat "$TMP/ps.out")"; return; }
  ok ps_hex_fields
}

t_ps_nonascii_name
t_ps_git_timeout
t_ps_fix_nul
t_ps_fix_symlink
t_ps_short_terms
t_ps_ledger_terms
t_ps_fix_base_moved
t_ps_fix_remote_diverged
t_ps_fix_branch_files_only
t_ps_hex_fields
t_ps_output_never_has_term

# ---------------------------------------------------------------------------
# scripts/decisions-block.py (plan task G3). The PR top, built from the ledger.

DB="$ROOT/scripts/decisions-block.py"
D_SESS='sess-db-0f0f-secret'                    # a consultant source: a session id
D_MEMPATH='/tmp/fake-db-mem-dir/db-private-note.md'
D_MEMBASE='db-private-note.md'                  # its basename

# dbrun NAME ARGS...: run the script; stdout in $TMP/db.out, exit code in DBRC.
dbrun() {
  "$PY" "$DB" "$@" > "$TMP/db.out" 2> "$TMP/db.err"
  DBRC=$?
}

# section NAME: the bullet lines of one "### NAME" section of $TMP/db.out.
section() {
  awk -v h="### $1" '$0 == h {on = 1; next} /^### / {on = 0} on && /^- / {print}' "$TMP/db.out"
}

# headings: the section names of $TMP/db.out, one per line.
headings() { sed -n 's/^### //p' "$TMP/db.out"; }

# db_ledger OUT: the fixture with private sources on q2, and an extra
# default-answered question q5 (no consultant answer).
db_ledger() {
  "$PY" - "$FIX" "$1" "$D_SESS" "$D_MEMPATH" <<'EOF'
import json, sys
l = json.load(open(sys.argv[1], encoding='utf-8'))
l['questions'][1]['sources'] = ['recall:' + sys.argv[3], 'memory:' + sys.argv[4]]
l['questions'][1]['answer'] = 'B per %s and %s' % (sys.argv[3], sys.argv[4].rsplit('/', 1)[1])
l['questions'].append({
    'qid': 'q5-port', 'code': 'q-5dfgh', 'kind': 'question', 'asked_at': 1765107000,
    'deadline': 1765108800, 'status': 'settled', 'answer': '8080', 'source': 'session',
    'answered_by': 'default', 'written_by_session': 'sess-fixture-1',
    'label': None, 'reason': 'no consultant answer', 'basis': None, 'sources': []})
json.dump(l, open(sys.argv[2], 'w', encoding='utf-8'), indent=2)
EOF
}

t_db_public() {
  reset_state
  db_ledger "$TMP/db-ledger.json" || { bad db_public "ledger"; return; }
  dbrun --ledger "$TMP/db-ledger.json" --visibility public
  [ "$DBRC" = 0 ] || { bad db_public "exit $DBRC: $(cat "$TMP/db.err")"; return; }
  local t
  for t in sources "$D_SESS" "$D_MEMBASE" "$D_MEMPATH" fake-db-mem-dir sess-fixture-1 fixture-note; do
    if grep -qF -- "$t" "$TMP/db.out"; then bad db_public "public output has: $t"; return; fi
  done
  # Acceptance 4: the label and the reason, plus the basis.
  section Decisions | grep -F 'q2-arch' | grep -qF 'consultant (Fable) — Guy silent 1 h (grounded)' \
    || { bad db_public "q2 row: $(section Decisions | grep -F q2-arch)"; return; }
  section Decisions | grep -F 'q2-arch' | grep -qF ': B per <redacted> and <redacted> — ' \
    || { bad db_public "q2 answer not scrubbed: $(section Decisions | grep -F q2-arch)"; return; }
  section Decisions | grep -F 'q1-mode' | grep -qE 'Full loop — Guy$' \
    || { bad db_public "q1 row: $(section Decisions | grep -F q1-mode)"; return; }
  ok db_public
}

t_db_private() {
  reset_state
  db_ledger "$TMP/db-ledger.json" || { bad db_private "ledger"; return; }
  dbrun --ledger "$TMP/db-ledger.json" --visibility private
  [ "$DBRC" = 0 ] || { bad db_private "exit $DBRC: $(cat "$TMP/db.err")"; return; }
  local row
  row="$(section Decisions | grep -F 'q2-arch')"
  printf '%s' "$row" | grep -qF 'consultant (Fable) — Guy silent 1 h (grounded)' || { bad db_private "q2 row: $row"; return; }
  printf '%s' "$row" | grep -qF "sources: recall:$D_SESS, memory:$D_MEMPATH" || { bad db_private "q2 sources: $row"; return; }
  printf '%s' "$row" | grep -qF 'session sess-fixture-1' || { bad db_private "q2 session id: $row"; return; }
  grep -qF -- "$D_MEMBASE" "$TMP/db.out" || { bad db_private "no basename"; return; }
  ok db_private
}

# Acceptance 13: a default row, in both visibilities.
t_db_default_row() {
  reset_state
  db_ledger "$TMP/db-ledger.json" || { bad db_default_row "ledger"; return; }
  local vis
  for vis in public private; do
    dbrun --ledger "$TMP/db-ledger.json" --visibility "$vis"
    [ "$DBRC" = 0 ] || { bad db_default_row "$vis exit $DBRC"; return; }
    section Decisions | grep -F 'q5-port' | grep -qF '8080 — default — no consultant answer' \
      || { bad db_default_row "$vis: $(section Decisions | grep -F q5-port)"; return; }
  done
  ok db_default_row
}

# Acceptance 7 + plan note 27 (HQ2): an outage written by ledger.py outage-open
# is listed, every window, open and closed, public and private, by --run or --ledger.
t_db_outages() {
  reset_state
  new_run || { bad db_outages "init"; return; }
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb wait --error 'ssh: timed out' || { bad db_outages "open 1"; return; }
  "$PY" "$LEDGER" outage-close --run "$RUN" || { bad db_outages "close"; return; }
  "$PY" "$LEDGER" outage-open --run "$RUN" --verb ask --error 'bridge down (queued)' || { bad db_outages "open 2"; return; }
  local vis rows
  for vis in public private; do
    dbrun --run "$RUN" --visibility "$vis"
    [ "$DBRC" = 0 ] || { bad db_outages "$vis --run exit $DBRC: $(cat "$TMP/db.err")"; return; }
    rows="$(section Outages)"
    [ "$(printf '%s\n' "$rows" | grep -c .)" = 2 ] || { bad db_outages "$vis rows: $rows"; return; }
    printf '%s' "$rows" | grep -F 'bridge down (queued)' | grep -qF 'still open' || { bad db_outages "$vis bridge row: $rows"; return; }
    if [ "$vis" = public ]; then
      # Public: the verb and the times only; the CLI's raw error line can name a host.
      printf '%s' "$rows" | grep -qF 'ssh: timed out' && { bad db_outages "public shows the raw error: $rows"; return; }
      printf '%s' "$rows" | grep -F 'wait: outage, from' | grep -qE ' to [0-9-]+ [0-9:]+ UTC' || { bad db_outages "$vis closed row: $rows"; return; }
    else
      printf '%s' "$rows" | grep -F 'wait: ssh: timed out' | grep -qE ' to [0-9-]+ [0-9:]+ UTC' || { bad db_outages "$vis closed row: $rows"; return; }
    fi
    dbrun --ledger "$RFILE" --visibility "$vis"
    section Outages | grep -qF 'bridge down (queued)' || { bad db_outages "$vis --ledger"; return; }
  done
  ok db_outages
}

# Empty sections are left out; a ledger with nothing to report prints nothing.
t_db_empty_omitted() {
  reset_state
  new_run || { bad db_empty_omitted "init"; return; }
  dbrun --run "$RUN" --visibility public
  [ "$DBRC" = 0 ] || { bad db_empty_omitted "exit $DBRC"; return; }
  [ ! -s "$TMP/db.out" ] || { bad db_empty_omitted "output for an empty run: $(cat "$TMP/db.out")"; return; }
  dbrun --ledger "$FIX" --visibility public
  local got
  got="$(headings | tr '\n' '|')"
  [ "$got" = 'Decisions|Not done / still to do|Outages|' ] || { bad db_empty_omitted "fixture headings: $got"; return; }
  ok db_empty_omitted
}

# Every section, in the brief's order, with the refused sync items file.
t_db_order() {
  reset_state
  mkdir -p "$STATE"
  cp "$FIX" "$STATE/$FIX_RUN.json"
  local f
  "$PY" "$LEDGER" skip --run "$FIX_RUN" --text 'send launch note: no answer in 1 h' || { bad db_order "skip"; return; }
  for f in majors_left disputed_not_fixed old_worktrees shape_hits leftover_minors still_to_do warnings; do
    "$PY" "$LEDGER" list-add --run "$FIX_RUN" --field "$f" --text "item of $f" || { bad db_order "list-add $f"; return; }
  done
  printf '%s\n%s\n%s\n' \
    '{"key":"answer:q-3n8pz:1","verb":"answer","error":"code already settled","at":1765109000}' \
    'torn{' \
    '{"key":"answer:q-3n8pz:1","verb":"answer","error":"code already settled","at":1765109001}' \
    > "$STATE/$FIX_RUN.sync-refused.jsonl"
  dbrun --run "$FIX_RUN" --visibility public --sync-refused "$STATE/$FIX_RUN.sync-refused.jsonl"
  [ "$DBRC" = 0 ] || { bad db_order "exit $DBRC: $(cat "$TMP/db.err")"; return; }
  local got want
  got="$(headings | tr '\n' '|')"
  want='Decisions|Not done / still to do|Skipped steps|Majors left by consultant|Disputed, not fixed|Outages|Old worktrees (option A)|Shape hits to check|Refused sync items|Leftover Minors|Warnings|'
  [ "$got" = "$want" ] || { bad db_order "headings: $got"; return; }
  [ "$(section 'Skipped steps')" = '- send launch note: no answer in 1 h' ] || { bad db_order "skipped: $(section 'Skipped steps')"; return; }
  [ "$(section 'Refused sync items')" = '- answer (answer:q-3n8pz:1): code already settled' ] \
    || { bad db_order "refused (one per key, torn line skipped): $(section 'Refused sync items')"; return; }
  [ "$(section 'Leftover Minors')" = '- item of leftover_minors' ] || { bad db_order "minors"; return; }
  # A missing refused file is no refused items, not an error.
  dbrun --run "$FIX_RUN" --visibility public --sync-refused "$STATE/none.sync-refused.jsonl"
  [ "$DBRC" = 0 ] || { bad db_order "missing refused file exit $DBRC"; return; }
  headings | grep -qF 'Refused sync items' && { bad db_order "refused section without a file"; return; }
  ok db_order
}

# NEEDS-APPROVAL steps that have not fully run, partly ran, dependents.
t_db_not_done() {
  reset_state
  mkdir -p "$STATE"
  cp "$FIX" "$STATE/$FIX_RUN.json"
  dbrun --run "$FIX_RUN" --visibility public
  local rows
  rows="$(section 'Not done / still to do')"
  printf '%s' "$rows" | grep -F 'send launch note' | grep -qF 'no answer yet' || { bad db_not_done "q3: $rows"; return; }
  printf '%s' "$rows" | grep -F 'delete fixture branch' | grep -qE 'answered yes, not run$' || { bad db_not_done "q4: $rows"; return; }
  printf '%s' "$rows" | grep -qx -- '- dependents: none found' || { bad db_not_done "none found: $rows"; return; }
  printf '%s\n' '{"code":"q-9xk4t","i":1,"at":1765106000}' > "$STATE/$FIX_RUN.ran.jsonl"
  "$PY" "$LEDGER" list-add --run "$FIX_RUN" --field still_to_do --text 'announce the release' || { bad db_not_done "list-add"; return; }
  dbrun --run "$FIX_RUN" --visibility public
  rows="$(section 'Not done / still to do')"
  printf '%s' "$rows" | grep -F 'send launch note' | grep -qF 'partly ran: calls 1..1' || { bad db_not_done "partly ran: $rows"; return; }
  printf '%s' "$rows" | grep -qx -- '- still to do: announce the release' || { bad db_not_done "still to do: $rows"; return; }
  printf '%s' "$rows" | grep -qF 'dependents: none found' && { bad db_not_done "none found with dependents: $rows"; return; }
  # Every call ran: the step is done, not listed.
  printf '%s\n' '{"code":"q-9xk4t","i":2,"at":1765106100}' >> "$STATE/$FIX_RUN.ran.jsonl"
  dbrun --run "$FIX_RUN" --visibility public
  section 'Not done / still to do' | grep -qF 'send launch note' && { bad db_not_done "a step that ran is listed"; return; }
  ok db_not_done
}

# An older ledger with an uppercase stored code: its ran calls still count.
t_db_uppercase_code() {
  reset_state
  mkdir -p "$STATE"
  "$PY" -c 'import json,sys; l=json.load(open(sys.argv[1])); l["questions"][2]["code"]="Q-9XK4T"; json.dump(l, open(sys.argv[2],"w"))' \
    "$FIX" "$STATE/$FIX_RUN.json"
  printf '%s\n' '{"code":"q-9xk4t","i":1,"at":1765106000}' > "$STATE/$FIX_RUN.ran.jsonl"
  dbrun --run "$FIX_RUN" --visibility public
  [ "$DBRC" = 0 ] || { bad db_uppercase_code "exit $DBRC: $(cat "$TMP/db.err")"; return; }
  section 'Not done / still to do' | grep -F 'send launch note' | grep -qF 'partly ran: calls 1..1' \
    || { bad db_uppercase_code "partly ran: $(section 'Not done / still to do')"; return; }
  printf '%s\n' '{"code":"q-9xk4t","i":2,"at":1765106100}' >> "$STATE/$FIX_RUN.ran.jsonl"
  dbrun --run "$FIX_RUN" --visibility public
  section 'Not done / still to do' | grep -qF 'send launch note' && { bad db_uppercase_code "a step that ran is listed"; return; }
  ok db_uppercase_code
}

t_db_usage() {
  reset_state
  dbrun --ledger "$FIX" --visibility secret
  [ "$DBRC" = 2 ] || { bad db_usage "bad visibility exit $DBRC"; return; }
  dbrun --ledger "$FIX" --run "$FIX_RUN" --visibility public
  [ "$DBRC" = 2 ] || { bad db_usage "--ledger and --run exit $DBRC"; return; }
  dbrun --visibility public
  [ "$DBRC" = 2 ] || { bad db_usage "no ledger exit $DBRC"; return; }
  dbrun --run run-20260101-0000-abcd --visibility public
  [ "$DBRC" = 1 ] || { bad db_usage "missing ledger exit $DBRC"; return; }
  printf '{"version": 2}\n' > "$TMP/bad-ledger.json"
  dbrun --ledger "$TMP/bad-ledger.json" --visibility public
  [ "$DBRC" = 1 ] || { bad db_usage "bad ledger exit $DBRC"; return; }
  [ ! -s "$TMP/db.out" ] || { bad db_usage "output on error"; return; }
  ok db_usage
}

t_db_public
t_db_private
t_db_default_row
t_db_outages
t_db_empty_omitted
t_db_order
t_db_not_done
t_db_uppercase_code
t_db_usage

# The ledger lines of references/autonomous.md (sections 2 and 11), run as written,
# give the rows decisions-block prints.
t_db_doc_lines() {
  reset_state
  new_run || { bad db_doc_lines "init"; return; }
  local s='sess-doc-1'
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q1-arch --kind your_call --deadline 1765200000 --code q-aaaaa || { bad db_doc_lines "add q1"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q1-arch status='"settled"' answer='"B"' source='"session"' answered_by='"consultant"' label='"consultant (Fable)"' reason='"Guy silent 1 h"' basis='"grounded"' sources='["doc-note.md"]' written_by_session="\"$s\"" \
    || { bad db_doc_lines "set q1"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q2-port --kind question --deadline 1765200000 --code q-bbbbb || { bad db_doc_lines "add q2"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q2-port status='"settled"' answer='"8080"' source='"session"' answered_by='"default"' reason='"no consultant answer"' written_by_session="\"$s\"" \
    || { bad db_doc_lines "set q2"; return; }
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q3-db --kind question --deadline 1765200000 --code q-ccccc || { bad db_doc_lines "add q3"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q3-db status='"settled"' answer='"moved to q-ddddd"' source='"session"' written_by_session="\"$s\"" \
    || { bad db_doc_lines "set q3"; return; }
  # The over-cap label has an apostrophe: written as the doc shows it.
  "$PY" "$LEDGER" question-add --run "$RUN" --qid q4-cap --kind question --deadline 1765200000 --code q-eeeee || { bad db_doc_lines "add q4"; return; }
  "$PY" "$LEDGER" question-set --run "$RUN" --qid q4-cap status='"settled"' answer='"A"' source='"session"' answered_by='"consultant"' label='"consultant (Fable, over cap with Guy'\''s OK)"' reason='"consultant recommends"' basis='"guess"' sources='[]' written_by_session="\"$s\"" \
    || { bad db_doc_lines "set q4"; return; }
  dbrun --run "$RUN" --visibility public
  [ "$DBRC" = 0 ] || { bad db_doc_lines "exit $DBRC: $(cat "$TMP/db.err")"; return; }
  section Decisions | grep -F 'q4-cap' | grep -qF "A — consultant (Fable, over cap with Guy's OK) — consultant recommends (guess)" \
    || { bad db_doc_lines "q4: $(cat "$TMP/db.out")"; return; }
  section Decisions | grep -F 'q1-arch' | grep -qF 'B — consultant (Fable) — Guy silent 1 h (grounded)' \
    || { bad db_doc_lines "q1: $(cat "$TMP/db.out")"; return; }
  section Decisions | grep -F 'q2-port' | grep -qF '8080 — default — no consultant answer' \
    || { bad db_doc_lines "q2: $(cat "$TMP/db.out")"; return; }
  section Decisions | grep -F 'q3-db' | grep -qE ': moved to q-ddddd$' || { bad db_doc_lines "q3: $(cat "$TMP/db.out")"; return; }
  if grep -qF -e doc-note -e "$s" "$TMP/db.out"; then bad db_doc_lines "public output has a source or session"; return; fi
  ok db_doc_lines
}

# A term with two spaces is redacted even after the text is folded to one line.
t_db_two_space_term() {
  reset_state
  "$PY" - "$FIX" "$TMP/db-ledger2.json" <<'PYEOF'
import json, sys
l = json.load(open(sys.argv[1], encoding='utf-8'))
l['questions'][1]['sources'] = ['two  space-src']
l['questions'][1]['answer'] = 'B per two  space-src'
json.dump(l, open(sys.argv[2], 'w', encoding='utf-8'))
PYEOF
  dbrun --ledger "$TMP/db-ledger2.json" --visibility public
  [ "$DBRC" = 0 ] || { bad db_two_space_term "exit $DBRC"; return; }
  if grep -qF -e 'two space-src' -e 'two  space-src' "$TMP/db.out"; then bad db_two_space_term "$(cat "$TMP/db.out")"; return; fi
  section Decisions | grep -F 'q2-arch' | grep -qF 'B per <redacted>' || { bad db_two_space_term "$(cat "$TMP/db.out")"; return; }
  ok db_two_space_term
}

t_db_doc_lines
t_db_two_space_term

echo "scripts tests: $PASS passed, $FAILED failed"
if [ "$FAILED" -ne 0 ]; then
  echo "failed:$FAILS" >&2
  exit 1
fi
