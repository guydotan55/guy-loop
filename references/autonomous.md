# guy-loop: autonomous mode (plugs)

Read this at Step 0 when the plug file exists, before the mode question. A
run with plugs asks every question through the ask-human CLI and in the
session at once (attended: the AskUserQuestion dialog; Autonomous: chat text), turns Autonomous after 30 minutes of silence, never stops mid-run and
never merges. Without plugs none of this applies: run the loop as SKILL.md
says.

Contents: 1 Plugs · 2 Consultant contract · 3 Start of a run · 4 Run line
refresh, resume, `/clear` · 5 Questions · 6 The 30-minute switch and back to
attended · 7 Autonomous · 8 Builds · 9 NEEDS-APPROVAL and builders ·
10 Irreversible steps · 11 Degraded mode · 12 Build reviews and final review ·
13 End

Words used below:
- **Plugs**: the keys of the plug file (section 1).
- `<ask_human>`: the plug's `ask_human` value, the ask-human CLI. Write the
  command name out in every call, never a shell variable: the permission
  allow rules match the literal command.
- `<ledger>`: `python3 ~/.claude/skills/guy-loop/scripts/ledger.py`. Same
  folder for `privacy-scan.py` and `decisions-block.py`. Write the path out.
- `<id>`: the run id. `<B>`: `${XDG_STATE_HOME:-~/.local/state}/guy-loop`.
  The ledger is `<B>/<id>.json`.
- **The user**: the person who started the run. The CLI's messages: 🔴 needs
  you (a question, or `notify --type alert`), ⚪ FYI (`notify --type fyi`),
  🔵 PR ready (`notify --type pr`). The CLI writes the headers and footers.
- **Writing to the user.** Every text the user reads on their phone (each
  `--text`, a question's `title`, `question` and option `reason`s) is short
  and plain: everyday words, at most 5 lines, one point per line as a `- `
  bullet. No shas, file:line refs, run ids, qids, file paths or inside words
  (ledger, tier, step boundary, slice, Minor); the reply code the CLI adds is
  the only id. Write "pull request", not "PR", and avoid "code", "reply" and
  "vote": the CLI marks a line with those words ⚠. Say what happened and what
  you need from them; the details go on the PR.
- **Attended**: questions wait for the user, 30-minute clocks. **Autonomous**:
  the consultant answers; questions that are the user's call go to the user
  with a 1-hour clock (section 7).
- **Settle**: give a question its final answer and record it.

## 1. Plugs

The plug file is `~/.claude/guy-loop.local.md`, one `key: value` per line:

```
consultant: <the consultant skill's name>
consultant_register: <the register command; the run id is appended>
ask_human: <the ask-human CLI's command name>
privacy_terms: <path to a private file, one exact term per line>
```

Plugs are on when `consultant` and `ask_human` are both set. They are **off**
(plain SKILL.md run: no ledger, no CLI calls) when:
- the file is missing;
- `ask_human` is set but `consultant` is not: say "ask_human without a
  consultant is not supported; running without plugs" in one line;
- `SAT_RUNNER_RUN_ID` is set (an unattended runner session ignores plugs);
- `CLAUDE_PID` or `CLAUDE_CODE_SESSION_ID` is missing from the Bash
  environment. One check covers this and the line above:
  `env | grep -E '^(CLAUDE_PID|CLAUDE_CODE_SESSION_ID|SAT_RUNNER_RUN_ID)='`.
  Say which one is missing and that plugs are off.

Plugs on → section 3 runs before the mode question, and the mode question
offers Autonomous too.

## 2. Consultant contract

The consultant is a read-only agent seat that answers numbered questions.
Its skill's contract wins if it differs from this summary.

**Dispatch.** `Agent(subagent_type: "<consultant>", model: "fable",
description: "fable consultant", prompt: …)`. Never pass `name` or
`team_name`. Never SendMessage the seat: every new question is a new
dispatch. The prompt starts with exactly these lines (split on `\n` only, no
CRLF, no blank line first):

```
CONSULTANT-CALLER: guy-loop
GUY-LOOP-RUN: <id>
CONSULTANT-REPO: <worktree absolute path>
```

The `CONSULTANT-REPO:` line only once a worktree exists. Then the context and
the questions `Q1..Qn`, each with 2-11 option labels, recommended first.
**One call per round** answers every open question of that moment.

**The answer** holds exactly one fenced ```` ```consultant ```` JSON block,
`version` 1, with one entry per question: `id`, `answer`, `why`, `basis`
(`grounded` or `guess`), `sources`, `your_call`, `your_call_reason` (an array
of `money`, `outside_send`, `data_loss`, `client_text`, `architecture`;
empty when `your_call` is false), `confidence`. The block does not name the
model: record it yourself from your dispatch and any deny you followed.

**Label and reason.** Every consultant answer carries one label, exactly one
of:
- `consultant (Fable)`
- `consultant (Opus, Fable cap reached)`
- `consultant (Fable, over cap with Guy's OK)`
- `consultant (Opus, Fable unavailable)`
- `consultant (Opus, retry)`

and one reason, saying why the answer was used: `Guy silent 1 h` (the user
got the question and did not answer within its hour), `consultant recommends`
(the consultant's pick used or shown first), or `no consultant answer` (with
the default). Write them as `<label> — <reason>`, e.g.
`consultant (Fable) — Guy silent 1 h`. A default, where no model answered, is
`default — no consultant answer`. Never write a consultant answer as the
user's. The ledger keeps `label`, `reason`, `basis` and `sources` as separate
fields of the question. Record a consultant answer with
`<ledger> question-set --run <id> --qid <qid> status='"settled"' answer=<json> source='"session"' answered_by='"consultant"' label='"<label>"' reason='"<reason>"' basis='"<grounded|guess>"' sources=<json list> written_by_session='"<session id>"'`
and a default with
`<ledger> question-set --run <id> --qid <qid> status='"settled"' answer=<json> source='"session"' answered_by='"default"' reason='"no consultant answer"' written_by_session='"<session id>"'`
(`<session id>` = `$CLAUDE_CODE_SESSION_ID`). A value with an apostrophe
closes the single quotes around it: write the over-cap label
`label='"consultant (Fable, over cap with Guy'\''s OK)"'`, and the same
`'\''` for an apostrophe in any answer. The PR's Decisions block reads
these fields (section 13).

**Caller duty.** A missing or invalid block → re-dispatch once with
`model: "opus"`, same brief, uncounted, labelled `consultant (Opus, retry)`.
A second failure, or `version` ≠ 1, = **no consultant answer**: each open
question takes its first (recommended) option, recorded as
`default — no consultant answer`. If the question matches the your-call topic
list (section 7), it still goes to the user as a 🔴 your-call question.

**Denies.** A guard may deny a dispatch. Follow its deny text and use the
matching label: cap reached or run ceiling → opus,
`consultant (Opus, Fable cap reached)`; guard error → opus,
`consultant (Opus, Fable unavailable)`; a header, model or `name` problem →
fix it and dispatch again. Two denies are never re-dispatched, because an opus
call would run the wrong agent file, not the seat: the shadow deny (ends
`…; Fable refused`) and the seat-file deny (the seat file is missing or
changed). That call = no consultant answer (caller duty above), plus one
`<ask_human> notify --run <id> --type alert --text "<the deny and the agent file it names>"`.
Never ask the user about a deny.

**Caps.** Per caller and day, across machines: guy-loop 12. A registered run
(section 3) may go past 12, up to a run ceiling of 30 calls in that run. At
the cap or the ceiling the deny sends the call to opus, never a question to
the user. Opus calls never count.

**Count line.** Every allowed call gets a count line from the guard, e.g.
`fable-consultant: Fable 2/12 today (guy-loop)`; an exempt run adds
`, run <id> exempt, <k>/30 in this run`. Append it, without the
`fable-consultant: ` prefix, to every 🔴 whose question the consultant
answered or pre-picked, and to the start ⚪ (section 7). Use the line the
guard printed for that very call; never compute a count.

**Fable main session.** A plug run always dispatches the seat, even when the
main session itself runs on Fable: this overrides the fable-consultant skill's
Fable-main skip.

`sources` are private (section 13).

## 3. Start of a run

Before the mode question, four tool calls in this order, each its own call so
its output stays in the transcript:

1. `<ledger> init --machine mac|server` → prints `<id> <path>`. It makes the
   run id (`run-<yyyymmdd-hhmm>-<4 hex>`) and the ledger file, with `pid` =
   `$CLAUDE_PID` (the resume check reads it).
2. `<ledger> progress --run <id> --step step-0` (the run's first step).
3. The register command: the plug's `consultant_register` value with `<id>`
   appended. Exit 0 prints `guy-loop run <id> registered (…)` and one JSON
   line; record its count with `<ledger> set --run <id> fable_count=<n>`.
   Exit 1 or 2 = not registered: carry on, on the daily cap only.
4. `<ask_human> run-start --run <id> --machine mac|server` → prints
   `guy-loop run <id> (ledger <path>)`. Exit 4 (macOS: local part done, the
   remote is down) → `<ledger> outage-open --run <id> --verb run-start --error "<its stderr line>"`
   and go on; the CLI queues the call and replays it. The error line stays
   in the ledger: a public PR's Decisions block prints only the verb and the
   times.

Then, still before the mode question:
- **Beat loop**: one Bash `run_in_background` call
  `<ask_human> beat-loop --run <id> --pid $CLAUDE_PID`. It beats every 10
  minutes for the session's whole life, retries queued work and ends by
  itself after `run-end`. Never kill it.
- **macOS**: one Bash call `caffeinate -i -w $CLAUDE_PID & echo $!`, then
  `<ask_human> run-update --run <id> --caffeinate-pid <the printed pid>`.
  The first chat line says "keep the lid open": a closed lid stops the run,
  and the user gets a stall alert after an hour.

When the worktree exists: `<ask_human> run-update --run <id> --worktree <abs path>`
and `<ledger> set --run <id> worktree='"<abs path>"'`. A run with no git repo
never passes `--worktree`.

**Ledger rules.** Only `<ledger>` writes the ledger; never Edit, Write or
hand-made JSON. `<ledger> progress --run <id> --step <step>` marks real
progress only (a step change, an answer recorded, a commit, a builder or
reviewer result), never a Monitor wake: the stuck watch reads it. At every
Codex launch: `<ledger> set --run <id> codex_attempt='"<attempt dir>"'`.
After every ledger change, mirror it:
`<ask_human> ledger --run <id> --file <ledger path>`. The commands:
`init`, `set`, `progress`, `question-add`, `question-set`, `outage-open`,
`outage-close`, `skip`, `list-add`, `privacy-alert-add`, `show`.

## 4. Run line refresh, resume, `/clear`

- **Refresh.** `<ask_human> run-update --run <id>` with no other flag prints
  the run line again. Call it, as its own tool call, after every compaction or
  resume, and right before each push, each `gh pr create` and each
  irreversible step. The permission classifier sees tool calls, not their
  output: this call is how it knows a run is live.
- **Resume** (`--resume` gives a new pid). If the conversation holds a run
  line and the ledger's `pid` ≠ `$CLAUDE_PID`, re-attach. The first tool call
  is `<ask_human> run-update --run <id> --pid $CLAUDE_PID --session $CLAUDE_CODE_SESSION_ID`.
  Then `<ledger> set --run <id> pid=$CLAUDE_PID`, restart the beat loop and
  (macOS) caffeinate with its `run-update --caffeinate-pid` as in section 3,
  re-arm the wait for every open code in the ledger (section 5), and re-arm
  the session timers of outage questions (section 11).
- **`/clear`** gives a new session id; `CLAUDE_PID` stays. Background tasks
  keep running, but the new conversation no longer knows the run. The beat
  loop lives on, so the CLI sends a stuck alert after 3 hours. The run's
  marker stays on the old session id, so in the new conversation the
  AskUserQuestion deny (autonomous runs only) and the approval checker no longer apply (the checker
  allows nothing). Only a human types `/clear`; the new conversation is not
  running the loop.

## 5. Questions

Every question the run meets goes out two ways at once. Which two depends
on the ledger's `mode`:

- **Attended** (`mode` is `attended`, or not set yet, as at the mode
  question): the phone copy through the CLI first, then the AskUserQuestion
  dialog with the same question and options. First answer wins.
- **Autonomous** (`mode` is `autonomous`): the chat text and the CLI only.
  A hook denies AskUserQuestion while the run's ledger says `autonomous`
  (nobody is at the dialog).

1. **Through the CLI** (both modes, always first): write a `q.json` under
   `<B>/<id>/` with a Bash call (the Edit and Write tools are denied under
   `<B>`), then `<ask_human> ask --run <id> --qid <qid> --file <q.json>`.
2. **Attended: the dialog.** One AskUserQuestion, same options, recommended
   first. The mode question has no recommendation (Step 0 never picks the
   mode): options Full, Skinny, Autonomous, each with its one-line
   description. While the dialog is open the session waits on it: no Monitor
   wake, and the 30-minute switch (section 6) can't fire until it closes. A
   phone answer doesn't close the dialog. When it closes, submit what it
   returned as a chat answer (below); `{accepted: false, winner}` means the
   phone answered first, so use the winner. Dialog denied or dismissed
   (e.g. the mode turned autonomous) → fall back to the chat text and wait on
   the code.
3. **Autonomous: the chat text**, dialog-shaped plain text: the question, the
   options as lettered bullets with the recommended one first and its reason,
   and "reply with the letter".

`q.json`: `title`, `question`, `options` (2-11 `{label, reason}`, recommended
first), `kind` (`question`, `your_call`, `irreversible` or `mode`),
`deadline_minutes` (30 attended; 60 for a your-call batch, an irreversible
step and a stop point), optional `batch`. Irreversible extras: section 10.
`<qid>` is yours, unique in the run, e.g. `q3-arch`. Record it first:
`<ledger> question-add --run <id> --qid <qid> --kind <kind> --deadline <epoch> [--batch <b>]`
(deadline = now + the minutes, pushed out by any overlap with the quiet window,
section 11), then the code with `<ledger> question-set --run <id> --qid <qid> code='"<code>"'`.
An irreversible question is recorded after its `ask` instead (section 10).

`ask` exits: 0 = sent, the code on stdout. 3 = queued: the code on line 1,
`queued_reason: window|bridge` on line 2; wait on the code as usual (section
11 for `bridge`). 5 = `expired` (section 10). 1 with a line that says
`the daemon refused ask:` (e.g. `bad q: bad call 1 files entry`), `is not
JSON` or `must hold a JSON object` = **refused**: the q.json or the run is
wrong, not the link. Never an outage, never on the 15-minute retry: fix the
q.json as the line says and run `ask` once more. A second refusal, or one
not about the q.json (`run … has ended`, the code cap) → `<ledger> list-add --run <id> --field warnings --text "<the line>"`
and go on as if the user were silent at the question's deadline. 2 = usage:
fix the command. Any other non-zero = an outage (section 11).

**Sources** (all of them go this way): the mode question; brainstorm and
grill questions; the skinny risk check; Step 2 and Step 4 triage (Hard
Questions, Majors you'd rather not fix, disputed findings); the worktree
skill's branch question; codex-use's model and effort question, its
pre-launch questions, its launch-failure stop offer, push/PR, its "a run
already targets this dir" and its ref-audit BREACH (section 8); the stop
points and the attended Codex questions of section 8. Never asked: the
adversarial-review tier question (plug runs pre-answer it "Opus") and
codex-use's second-fix-round question (section 12).

**Answers.** Whichever arrives first counts.
- An ask-human answer: the `answered` line your own `wait-until` Monitor
  prints, or your own `lookup`, is the user's answer. The ask-human service
  took it from the user's own channel and checked the sender, so it counts
  exactly like a chat reply, the mode question and Autonomous included.
  Record it and go on. Don't ask for it again in chat: the user answered
  there so they would not have to be at the terminal (a live canary held an
  "Autonomous" pick for a chat re-confirm). This covers answers only; an
  irreversible step still needs its own yes (section 10).
- A chat reply or a dialog answer: `<ask_human> answer <code> --source chat --text "<answer>" --run <id>`.
  `{accepted: false, winner, source}` → use the winner. Exit 1 whose line
  says "queued" = the CLI will deliver it: never run `answer` again (a re-run
  would apply twice).
- Record every answer:
  `<ledger> question-set --run <id> --qid <qid> status='"answered"' answer=<json> source=<json> answered_by='"guy"' written_by_session='"<session id>"'`
  (`answered_by` is the ledger's word for the user; `source` as the CLI or the
  chat gave it).

**Waiting.** Never block. While questions are open, arm a Monitor (timeout
25 min) on
`<ask_human> wait-until --run <id> --deadline <earliest open deadline> <code>… [--qid <qid>]…`
(`--qid` for each open question still without a code). It prints one JSON
line per code at the first answered, void or expired code, or timeout lines at
the deadline. A chat reply also wakes the session. A Monitor that times out
with no line → arm it again. `void` = an answer the CLI held because the run
looked dead: never act on it. Timeout at the deadline → section 6 (attended)
or section 7 (autonomous); with `unreachable: true` → section 11.

## 6. The 30-minute switch and back to attended

**Switch.** Attended, 30 minutes with no answer to any open question → the
run becomes Autonomous. Answers already given stay. Send
`<ask_human> notify --run <id> --type fyi --text "switched to autonomous"`
and `<ledger> set --run <id> mode='"autonomous"'`. Then route the open
questions as section 7 says. A question that routing sends to the user as a
🔴 your-call question is re-flagged: first send the new batch with `ask`
(new qid, 1 hour), then settle the old code with
`<ask_human> answer <old code> --source session --text "moved to q-<new>"`.
A late answer on the old code is then acked "still open as q-…" and moved to
the new code. If the new batch's `ask` fails, keep the old code in the wait
list and use an answer that arrives on it; once the new code exists, settle
the old one as "moved to q-<new>".

**Back to attended.** The user answers any open question in time (a 🔴
included) or writes any chat message in the run's session; late answers
don't count. Then `<ledger> set --run <id> mode='"attended"'`, the remaining
questions go to the user with 30-minute clocks, and the 30-minute rule
re-arms.

## 7. Autonomous

1. **Start ⚪** (`notify --type fyi`): the task, the machine, the defaults
   (Opus reviews, Codex gpt-6.1-sol high), today's consultant count line
   (section 2), and on macOS "keep the lid open".
2. **The consultant** answers all open questions, one call per round, and
   picks full or skinny with skinny's risk check. Its answers are written
   `<label> — consultant recommends`. No consultant answer → the recommended
   defaults, `default — no consultant answer`. Settle each answered question
   that has a code with `answer <code> --source session --text <X>` (section
   11).
3. **Your-call routing.** A question goes to the user as a 🔴 your-call
   question when the consultant sets `your_call`, OR when your own check
   matches the topic list: price, payment or billing; sending anything to
   anyone but the user; deleting or migrating real data; text that clients or
   the public will read; architecture or infrastructure direction. All 🔴
   your-call questions of one round go out as one batch with one shared
   1-hour deadline (one `batch` id, `kind: your_call`, 60 minutes), the
   consultant's pick first with its label and count line. Beats and other
   work go on meanwhile. Unanswered at the deadline → the consultant's answer
   is used, written `<label> — Guy silent 1 h`, e.g.
   `consultant (Fable) — Guy silent 1 h`.
4. **Reviews** as in the chosen loop, every spec and plan reviewer on Opus;
   no tier question. Full has no round cap. Step 2.2 items go to the
   consultant; any it flags as the user's call go to the user as in 3.
   Consultant answers go to the next reviewer in their own block, headed
   "consultant decisions (not Guy) — challenge on facts only", never among
   the locked decisions. A consultant "leave it" on a Major counts as
   agreed-deferred for the clean test, always goes to the user as a 🔴
   your-call question, and is listed at the top of the PR as "Major left by
   consultant" (`<ledger> list-add --run <id> --field majors_left --text "<finding>"`).
   **Disputed findings never go to the consultant.** In full they go to the
   next fresh reviewer as usual. In skinny (no next round) they go to the
   user as a 🔴 your-call question; 1 hour of silence leaves the finding
   unfixed, listed at the top of the PR as "disputed, not fixed"
   (`list-add --field disputed_not_fixed`).
   **One triage call**: one consultant call per triage serves both
   adversarial-review's triage step and Step 2.2. Attended: its pick becomes
   the first option, shown with its label and `consultant recommends`.
   Autonomous: it is the answer.
5. **Build**: section 8. The worktree is made without asking.
6. **End**: section 13. Never merges.
7. **Never stops mid-run.** A Blocker the loop can't fix → a 🔴 your-call
   question; 1 hour of silence → the consultant decides, written
   `<label> — Guy silent 1 h`.

## 8. Builds

With plugs, this section replaces SKILL.md Step 5's "Codex is logged out →
stop and tell the user" line and opus-fallback.md rule 12. Everything else
in Step 5 and [opus-fallback.md](opus-fallback.md) still applies.
Autonomous: Codex gpt-6.1-sol high with no model question; push + PR → yes.

**Three more Opus triggers**, besides 90% usage and `limit-hit`:
- **(a) Codex logged out at preflight.** No Codex run exists: Opus builds the
  slice from its start, like opus-fallback's "≥ 90% at start" path. ⚪
  `Codex logged out, Opus builds`.
- **(b) Codex fails to launch, after one retry.** A Codex run exists →
  opus-fallback rules 6-7 (`--finish`, `--audit`, then
  `codex-handover.sh <attempt> --plan <plan> --tasks <slice IDs>` with its
  WIP patch and trailer check); none → Opus from the slice's start. ⚪
  `Codex failed to launch, Opus builds`.
- **(c) Codex ended a build or fix attempt without `turn.completed`**, and it
  is not `limit-hit` (`turn.failed` with another error, the process died, a
  non-zero exit, no structured report). Clean tree → one `--resume` with a
  "continue the remaining plan tasks" brief. A second failure → rules 6-7,
  then Opus builders for the remaining tasks; ⚪
  `Codex failed mid-build, Opus builds`. Tree dirty after the failure → skip
  the resume and go straight to rules 6-7 (the handover saves the WIP patch
  and cleans the tree).

Then Opus builders per opus-fallback rules 8-10, with section 9's DON'Ts. In
every path the remaining tasks exclude NEEDS-APPROVAL steps and their
dependents (section 9).

**Later slices.** After (a), a later slice goes back to Codex once its
preflight login check passes. After (b) or (c), the next slice tries Codex
once more; a second (b)/(c) episode in the run → the rest of the run on Opus,
⚪ `Codex failed twice, Opus builds the rest`. The counter is per episode:
(b) = a launch failure plus its one retry; (c) = a mid-build failure plus its
single `--resume`. Keep it with `<ledger> set --run <id> codex_failure_episodes=<n>`.
Usage handovers keep opus-fallback rule 2: back to Codex under 90%.

**Attended questions.** Logged out → "log in, or let Opus build?"; (c) →
"resume Codex once more, or let Opus build?". Recommended: Opus. The 30-minute
switch applies; if it fires while the (c) question is open, the autonomous
path runs: one `--resume`, then Opus.

**"A run already targets this dir"** (codex-use): only this run's own
earlier attempt is watched (alive) or `--finish`ed (dead) before launching.
Any other run there is a Blocker (section 7, item 7).

**Ref audit.** Plug runs audit with
`codex-status.sh --audit <run> --refs heads,tags`, then check each flagged ref
against the branches of live `git worktree list` entries. Only refs nothing
explains count as a BREACH, a Blocker (section 7, item 7).

**Stop points.** Where opus-fallback.md says stop, a plug run asks instead:

| Stop point | Plug run |
|---|---|
| dirty tree before a launch or `--resume` | 🔴 your-call question, options A/B |
| handover refusal (wrong branch, live `index.lock`, bad plan) | 🔴 your-call question, options A/B |
| plan or `Plan-Task:` trailer mismatch (`codex-handover.sh` exit 3, or the section 9 cross-check) | 🔴 your-call question, options A/B |

Fixed options: **A** (recommended) "Opus rebuilds the remaining tasks on a new
branch off the last clean commit"; **B** "open the PR with what is built, list
the rest as Not done". Attended: the normal 30-minute switch. Autonomous: 1
hour of silence → the consultant picks A or B; no consultant answer → A. A
bad plan (zero tasks, or it can't be parsed) lists B first and makes it the
default.

**Option A in detail:**
- a new branch `<run branch>-r<n>` in a new worktree, off the run branch's
  last commit whose slice review is clean (no clean slice yet: off the run
  branch's base). The PR comes from that branch;
- save the old worktree's `git diff`, untracked files included (`git add -N`
  first), to `${XDG_STATE_HOME:-~/.local/state}/guy-loop/<run-id>/option-a-<n>.diff`.
  Leave the old worktree in place and list it at the top of the PR
  (`list-add --field old_worktrees`);
- `<ask_human> run-update --run <id> --worktree <new path>` and the same in
  the ledger;
- Opus rebuilds the remaining tasks, NEEDS-APPROVAL steps and their
  dependents excluded.

## 9. NEEDS-APPROVAL and builders

Codex runs with network and is told to decide, not ask. So, in every plug run:

1. **At plan time** (Step 3) mark each task or task step that does an
   irreversible thing (section 10) `NEEDS-APPROVAL: <step>`, rollout and
   install tasks included. Each mark lists the step's prerequisite tasks and
   its dependent tasks. The step **and its dependents** are taken out of
   every build brief; this session owns them and runs them only as section 10
   says.
2. **Every remaining-task computation** excludes NEEDS-APPROVAL steps and
   their dependents, plan-marked or reported: the first build, the handover's
   remaining tasks, Opus from a slice's start, triggers (a)/(b)/(c) and
   stop-point option A. The cross-check against
   `codex-handover.sh <attempt> --plan <plan> --tasks <slice IDs>` removes the
   same tasks from the script's `UNTRAILERED` lines before comparing; a
   difference made only by excluded tasks is not a mismatch.
3. **Every Codex brief's DON'T list and every Opus builder brief** gets,
   verbatim: "no messages to anyone, no deploys, no deleting or migrating
   data outside the worktree, no paid API calls; if a task needs one, leave
   that part undone and list it under Not done as `NEEDS-APPROVAL: <step>`".
   An Opus builder brief also gets "Do not write outside the worktree except
   /tmp" (Codex's template already has it).
4. **A reported step** (a builder's `NEEDS-APPROVAL`, not marked in the plan):
   find its dependents in the plan (task references, shared files) and record
   them (`list-add --field still_to_do`); none found → the PR says
   "dependents: none found". Every NEEDS-APPROVAL step, marked or reported,
   becomes an irreversible question (section 10).
5. **Screen codex-use's Step 7 "How to verify" commands** against section 10's
   list before running them. Don't run one that counts; list it.

Nothing checks Codex's commands as it runs them: for Codex this is
instruction only.

## 10. Irreversible steps

**What counts:** sending a message, email or post to anyone but the user;
deleting or migrating data outside the worktree (database rows, server files,
cloud objects); paid third-party API calls (not the Claude or Codex work
itself); production deploys; pushes to a default branch (never allowed
anyway); any write outside the worktree except `/tmp` and the run's own state
files; global or system installs; launchd, service, daemon or gateway
restarts; live config on any machine (`~/.claude*` settings, hooks, skills,
agents); `git pull` or checkout in any other clone.
**Not irreversible:** codex-use run dirs, the register command's log append,
`git worktree add`, review packages, the session scratchpad, `<B>`, and
dependency installs inside the worktree.

**Asking.** One `irreversible` question per step, sent only by this session,
never answered by the consultant. Its `q.json` adds `branch`, `commit` (the
head now), `pr_url` (null before the PR) and `calls`: the ordered exact calls
the yes approves, each `{"tool": "Bash", "command": "<full command>"}` or
`{"tool": "<MCP tool name>", "arguments": {…}}`, plus `files: [{path,
sha256}]` for every file the call executes (a script, a SQL file;
absolute paths). Each entry is exactly `{path, sha256}`, the sha256 from
`shasum -a 256 <file>` (the first word); an entry without it is refused. A
top-level `files` list in the q.json applies to every call. No
unhashed indirection: a call that runs a file lists it. Numbers in arguments
are whole numbers only; a call with a fraction can't be approved by hash. The
CLI makes the two-option poll and adds the branch-head, scripts and
unreviewed-PR lines. The chat text shows every call and asks for
`q-xxxxx yes` or `q-xxxxx no` (the real code) instead of a letter, and says in
one sentence that the yes covers all N listed calls. Keep the `q.json`. After
`ask` gives the code, read the daemon's expiry with
`<ask_human> lookup <code> --run <id>` (its `expires_at`: the ask + 24 hours,
pushed out by any overlap with the quiet window), then
`<ledger> question-add --run <id> --qid <qid> --kind irreversible --deadline <epoch> --q-file <q.json> --code <code> --asked-at <epoch> --expires-at <its expires_at>`.
It stores each call's canonical hash (never compute call hashes yourself)
and copies the file hashes from the q.json. With no code yet (an outage ask),
leave out `--code` and pass `--expires-at` = the ask + 24 hours pushed out by
its overlap with the quiet window, as for a deadline (section 11); once the
code appears, copy `lookup`'s value in (outage asks, below). The ledger's
`expires_at` is always the daemon's: the checklist, `wait-window --until`
and the park all read it.

**Silence.** 1 hour without an answer → skip the step in the ledger only
(`<ledger> skip --run <id> --text "<step>: no answer in 1 h"`), finish the
rest and list it at the top of the PR. Never `answer --source session` on an
irreversible code: it stays open, the CLI re-asks every 2 hours, and a yes
within 24 hours still runs the step.

**Yes and No.** A yes counts only from the CLI's `wait` (its line carries
the calls) or from the user's own chat `q-xxxxx yes`. Record a chat yes or no
with `<ask_human> answer <code> --source chat --text yes|no --run <id>`, and in
the ledger with `source: "chat"`, `answered_by: "guy"` and
`written_by_session` = `$CLAUDE_CODE_SESSION_ID` (the checklist passes a chat
yes only then). For an irreversible code the session never uses `answer`'s
winner: the status in `lookup` decides. After the user's No the step never
runs, whatever `answer` returns.

**Timing.**
- Ask only after the step's prerequisite tasks are built and their slice
  reviews are clean. During the hour, keep building the tasks that don't
  depend on it.
- Run a step only at a **step boundary**: no builder or fixer running in the
  worktree.
- **Pre-PR yes**: wait until the current Codex run and its slice reviews end,
  run the step (checklist below), then build its dependents with one Opus
  builder per task (section 9 DON'Ts), each with its slice review. A **late
  pre-PR yes** (after the 1-hour skip, before the PR) is the same.
- **Waiting on the quiet window** (section 11). End known (the window, with
  an `ok` holiday file): hold the PR; after the window the step runs, its
  dependents are built and reviewed, then the PR opens. End unknown (the
  holiday file is not `ok`, or `wait-window --pre-pr` prints `end-unknown`):
  open the PR now, list the step and its dependents as still to do, and run
  the step after the PR if the checklist passes within its 24 hours. A broken
  holiday file during the window: hold until the window ends; still blocked
  then → end unknown.
- After a No, a skip or a post-PR yes, the dependents stay unbuilt: listed
  with the step at the top of the PR, or "still to do" in the PR comment.

**Before each call: one checklist.** Right before **each** call of the step:
`<ask_human> run-update --run <id>` once per step, then
`<ask_human> lookup [<code>] --run <id> --call <call file>` (the call's JSON).
Calls run in order; `lookup` refuses call i before calls 1..i-1 ran. It prints
one JSON line. Act on `result`:
- `pass` → run the call now, exactly as recorded, as the very next tool call.
- `ran` → it already ran (a resume or compaction in between); go to the next
  call.
- `wait` or `no-code` → one background call
  `<ask_human> wait-window --code <code> --run <id> --call <call file> --until <expires_at>`
  (`--qid <qid>` instead of `--code` while there is no code; add `--pre-pr`
  before the PR). It prints one word. `pass` → run `lookup` again (only
  `lookup` clears a call to run); `end-unknown` → the end-unknown case above;
  anything else → as that result here. It sends the "runs after …" or
  "holiday list out of date" ack itself.
- `stale` → a file changed since the ask. The call doesn't run. Re-ask calls
  k+1..n (`k` in the line) as a new question, then settle the old code with
  `<ask_human> answer <old code> --source session --text "superseded by q-<new>"`
  (the one session answer an irreversible code takes). The new code keeps the
  old expiry; copy it into the ledger with
  `<ledger> question-set --run <id> --qid <new qid> irreversible.expires_at=<old expires_at>`.
  After the PR, re-ask as below.
- `skip` → the step is skipped; `reason` says why. List it on the PR, with
  "partly ran: calls 1..k" when k > 0.

Also in the line: `reask_in_chat: true` → the chat re-ask below, before call
1. `retry` → after a failed call, `allowed` = one retry within 10 minutes;
`spent` = no more tries, "couldn't run".

**Blocked calls.** never retry an action the classifier blocked; record 'couldn't run', list it on the PR, move on.
A call the approval checker allowed but whose run was never reported (another
hook denied it, the session died in between) stays blocked for the chat-app
path: only a chat yes can run it now; otherwise it is "couldn't run" too.

**Result ack.** After an irreversible step runs, the result ack names the
head sha that ran, and the commits added since the ask:
`<ask_human> notify --run <id> --type ack --code <code> --text "Done: <what ran, in plain words>. Version <first 7 of the sha>, <n> new changes since you said yes."`.
Blocked: `--text "Couldn't run: <reason, plain words>. Noted on the pull request."`.

**After the PR.** Steps still pending keep the session parked: one
`run_in_background` call
`<ask_human> wait-until --run <id> --deadline <latest expires_at> <codes>… [--qid <qid>]…`,
not a re-armed Monitor. On a yes: refresh the run line, re-check the PR
(`gh pr view <url> --json state,headRefOid`), run the step through the
checklist, comment on the PR, and only then send the result ack. If the PR
was merged or its head moved since the ask, run the recorded calls verbatim,
or re-ask with the new calls (a new 🔴; the old yes is not used; the old code
settled "superseded by q-<new>" as above). Never retarget an approved call
silently. A No or `expired` → noted on the PR. Each settled code ends its
part of the park.

**Chat re-ask.** Where `lookup` says `reask_in_chat: true`, ask in the chat
right before call 1: "run <calls> now? reply `q-xxxxx yes`". Also send
`<ask_human> notify --run <id> --type alert --text "answer <code> in the session chat, or vote Yes on the poll"`,
and wait in one background
`<ask_human> wait-until --run <id> --waiting chat-reask --deadline <epoch> <code>`,
deadline = min(re-ask + 1 hour, `expires_at`) before the PR, `expires_at`
after it. At the deadline the step is skipped, "couldn't run". Before the PR,
1 hour unanswered → the end-unknown case: open the PR now.

**Outage asks** (no code yet, section 11). The chat text asks for
`<qid> yes` / `<qid> no`; store the answer in the ledger. Retry
`<ask_human> ask --run <id> --qid <qid> --file <q.json> --asked-at <asked_at>`
(plus `--chat-answer yes|no` once the user answered) at most every 15
minutes (not after a refusal, section 5); the beat loop retries too. Stop
when the calls ran, at `expires_at`, or once the question is settled. `ask`
exit 5 = `expired`: the 24 hours are over; skip the step. When a code first
appears (`lookup --qid`), record it and its expiry with
`<ledger> question-set --run <id> --qid <qid> code='"<code>"' irreversible.expires_at=<lookup's expires_at>`,
send the chat answer with `answer <code> --source chat --text yes|no`, then
run `ask --qid <qid> --file <q.json>` once in the foreground and re-post the
chat text with the code.

## 11. Degraded mode

**Outages.** Only `ask` failures open an outage. `ask` non-zero other than 3,
5, a refusal and a usage error (section 5) → `<ledger> outage-open --run <id> --verb ask --error "<its stderr line>"`,
keep the question in the chat and run session timers. The error line stays
in the ledger: a public PR's Decisions block prints only the verb and the
times (`bridge down (queued)` as is). `ask` exit 3 is not an
outage for the clocks: wait on the code as usual. With
`queued_reason: bridge`, still record
`<ledger> outage-open --run <id> --verb ask --error "bridge down (queued)"`
so the PR lists it. `queued_reason: window` is not an outage.
`ask` exit 5 (expired) is not an outage. Each new question tries `ask` first;
after the next `ask` that exits 0, `<ledger> outage-close --run <id>`.
Questions asked during an outage are not sent again (the CLI may still
deliver them late), except irreversible ones (section 10).

**Other failures.** A failing `wait-until` retries inside itself; not an
outage. State-changing verbs (`run-start`, `answer`, `pr-opened`,
`notify --type pr|ack`, `run-end`) that can't reach the CLI's server go into
the CLI's own sync file and replay later; their exit-1 line says "queued".
Never run them again and never edit that file. Items it refused land in
`<B>/<id>.sync-refused.jsonl` (section 13). `beat`, `ledger`, `window` and
`lookup` failures are only logged.

**Session timers.** During an outage the session keeps the clocks. Each
question's absolute deadline is in the ledger. Arm a Monitor (timeout 25
min) on `until [ $(date +%s) -ge <epoch> ]; do sleep 30; done` and re-arm it
until the deadline. Same 30-minute and 1-hour rules: at the deadline, go on
exactly as if the user were silent. The same holds when `wait-until` ends at
the deadline with `unreachable: true`. Session timers read `deadline`, never
`expires_at`. Parked (only irreversible steps pending) or frozen (every open
clock held by the quiet window, nothing else running): one
`run_in_background` call instead, `wait-until` or the same `until` loop, to
the latest irreversible `expires_at` (parked) or the earliest open
`deadline` (frozen).

**Settled by the session.** When the session settles a question itself (its
timer, the consultant, a default), report it with
`<ask_human> answer <code> --source session --text <X>` whenever it can, so
the CLI drops queued sends and uses X in late acks. Never for an irreversible
code (except "superseded by", section 10). Record every settlement in the
ledger too: a consultant answer or a default with section 2's lines; a code
settled only to hand over to a new one ("moved to q-<new>", section 6;
"superseded by q-<new>", section 10) with
`<ledger> question-set --run <id> --qid <old qid> status='"settled"' answer='"<moved to|superseded by> q-<new>"' source='"session"' written_by_session='"<session id>"'`.

**The quiet window** (Shabbat). The CLI holds sends and question clocks in a
weekly window and on the holidays of its list. `<ask_human> window` prints
the current or next window (start and end epochs), whether now is in it, and
the holiday file's status. Push each deadline out by its overlap with the
window. CLI unreachable → use the weekly window only (Friday 16:30 to
Saturday 20:00, Asia/Jerusalem) and add a warning
(`list-add --field warnings`). Building and reviewing go on in the window.

**Lost replies.** `ask` timed out or failed after the CLI may have queued it
→ later run `<ask_human> lookup --run <id> --qid <qid>` to get the code. A
repeat `ask` with the same `--qid` is safe.

## 12. Build reviews and final review

- **Every build slice** (Codex's commits for a plan task, or an Opus builder
  task) gets the per-slice review of [build-reviews.md](build-reviews.md):
  BASE before the slice, the review package, a fresh Sonnet with SDD's task
  reviewer prompt, the builder fixes, a fresh Sonnet re-review, repeat until
  clean. No cap and no second-fix-round question, attended or autonomous. In
  plug runs this replaces build-reviews.md step 4's one fix round and
  opus-fallback.md rule 9's single fix round.
- **Final review** of the whole branch (`MERGE_BASE..HEAD`), started by itself
  when the build ends, as build-reviews.md "Final review" says:
  - **Full** (picked at the start by the user or the consultant): the risky
    check, then together the fresh Opus worker with `code-reviewer.md`,
    `/code-review high <branch>` run by the main session itself, and
    adversarial-review on a fresh Opus only if the check found something
    risky. No question: the run's mode is the consent.
  - **Skinny**: one fresh Sonnet worker with `code-reviewer.md`; skipped when
    the build had one slice.
  - **Both**: merge and check the findings, then a fixer and a scoped Sonnet
    re-review (`re-review-prompt.md`), repeated until no Blocker or Major
    remains. Leftover Minors go to the top of the PR, and only their count
    into the 🔵 (`list-add --field leftover_minors`).
- `/code-review ultra` is never automatic; it stays the user's call.

## 13. End

1. **Visibility**: `python3 ~/.claude/skills/guy-loop/scripts/privacy-scan.py visibility`
   → `public` or `private` (no remote or an error = public). Private: the
   Decisions block in full. Public: each consultant decision as the decision,
   its label and reason and `(grounded|guess)` only; `sources` go only to the
   ledger.
2. **Before every push to a public repo**: `privacy-scan.py scan --base <base> --terms <privacy_terms file> --ledger <ledger path>`
   (`<base>` = the branch's base; after the first push, `origin/<branch>`). It
   prints `{exact, shape}` and never the terms.
   - **Exact hits**: `privacy-scan.py fix --base <base> --terms … --ledger … --message "<clean commit message>"`
     redacts to `<redacted>` in the files the branch changed and squashes
     onto the merge base with `<base>`, or onto `origin/<branch>` once pushed
     (never a force push); exit 1 = still dirty, don't push. Record each
     redaction from its output with
     `<ledger> list-add --run <id> --field privacy_redactions --text "<term_sha256>: <files>"`.
     Then run the project's verify command again on the rebuilt branch.
     Never push an exact hit. An exact privacy hit in the branch name: rename
     the branch before the push.
   - **Shape hits** are pushed and listed for the user: in the ledger
     (`list-add --field shape_hits`), the 🔵 and any 🔴 sent while they are
     open. Never rewritten.
   - **Exit 4, terms file missing**: no push. A 🔴 your-call question (60
     minutes) with fixed options: A (recommended) "don't push; end with ⚪
     'not pushed: privacy terms file missing', branch kept locally"; B "I
     fixed the file, check again". Silence → A, never the consultant.
   - **Any other non-zero exit of privacy-scan.py** (2 usage, 3 runtime
     error such as a dirty tree or `origin/<branch>` not an ancestor of
     HEAD, `fix` exit 1): don't push and don't post. Record it with
     `<ledger> list-add --run <id> --field warnings --text "privacy-scan <verb> exit <n>: <its stderr line>"`
     and tell the user with
     `<ask_human> notify --run <id> --type alert --text "privacy-scan <verb> exit <n>; not pushed"`.
     Fix the cause and scan again; if it can't be fixed, end as exit 4's A
     (not pushed, branch kept locally).
   - **Already public**: when the terms list or the consultant sources grow
     after the first push, scan `--base <base> --upto origin/<branch>`. Each
     new (term, commit) hit gets one 🔴 alert, "already public in <commit>;
     the force push is yours to do", recorded in the ledger with
     `<ledger> privacy-alert-add --run <id> --json '{"term_sha256": "<sha>", "commit": "<commit>"}'`
     (the scan's hit, kept once) and never sent again. Keep pushing new
     commits.
3. **PR text** (public repo): write the title and body to a file and run
   `privacy-scan.py text --file <f> --terms … --ledger …` before
   `gh pr create`, and before every `gh pr comment` and PR edit. Exit 1 =
   an exact hit in the text: rewrite it without the term and run `text`
   again; never post it. Any other non-zero: as in 2.
4. **PR body**: the output of
   `python3 ~/.claude/skills/guy-loop/scripts/decisions-block.py --ledger <ledger path> --visibility public|private --sync-refused <B>/<id>.sync-refused.jsonl`
   first, then the usual summary.
5. **Open it**: `run-update --run <id>`, push, `run-update --run <id>`,
   `gh pr create`. Then `<ledger> set --run <id> state='"pr-opened"'`, the
   🔵 (`notify --type pr`: the link, then at most 4 short bullets: what it
   does, anything left for the user to check before merging, and how many
   small issues are left (the list stays on the PR). The CLI adds "waiting
   for your merge" itself; shape hits stay on the PR, and consultant sources
   never go in the chat (the decisions block decides where they may appear)),
   and
   `<ask_human> pr-opened --run <id> --url <url> [--pending-qid <qid>:<expires_at>]…`
   (one `--pending-qid` per irreversible question still without a code).
6. **Never merges.** No `gh pr merge`, no push to main or master; the user
   merges the PR. A hook also blocks merges while the run is live.
7. **Done**: once no irreversible step is pending (section 10, after the PR),
   `<ledger> set --run <id> state='"ended"'`, mirror it, then
   `<ask_human> run-end --run <id>`. It stops caffeinate, removes the run's
   marker and delivers anything queued; the beat loop ends by itself.
