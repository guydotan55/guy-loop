---
name: guy-loop
description: A spec-to-build loop with two modes, asked at the start. Full loop - writes the spec with the user (brainstorming), takes it through up to 2 adversarial-review rounds (fresh Opus agent each round), writes the implementation plan, runs 1 adversarial-review on the plan (fresh Opus agent), then hands the build to Codex via codex-use. Skinny loop - same spec, 1 adversarial-review round by a fresh Sonnet agent, one fix round, the plan (not reviewed), then Codex via codex-use. Use when the user says "/guy-loop", "guy-loop", "let's do our loop", "run the loop on this spec/idea", or "spec it, review it, plan it, then codex it". If a spec already exists, asks the mode, then starts at the review step.
---

# guy-loop

Idea → spec → reviewed spec → plan → reviewed plan (full loop only) → Codex build. The main session is
the author: it fixes findings between rounds. Reviewers are always freshly spawned
agents so no reviewer has seen a previous round's reasoning.

Two modes, chosen in Step 0:

| | Full loop | Skinny loop |
|---|---|---|
| Spec reviews | up to 2, fresh **Opus** each | exactly 1, fresh **Sonnet** |
| Fix rounds | after each review | 1, after the single review |
| Plan | written | written |
| Plan review | 1, fresh Opus | none |
| Build | Codex via codex-use | Codex via codex-use |
| Review passes total | max 3 | 1 |

Skinny is for small or low-risk changes where one cheap independent read is
enough. The diagram below is the full loop; skinny is
`spec ──► approve ──► Sonnet review ──► fix ──► write plan ──► /codex-use`.

Requires these skills: [superpowers](https://github.com/obra/superpowers)
(`brainstorming`, `writing-plans`),
[adversarial-review](https://github.com/guydotan55/adversarial-review) and
[codex-use](https://github.com/guydotan55/codex-use).

```
idea ──► write spec ──► user approves draft
                                 │
                                 ▼
                             review 1 ──► SHIP IT? ──yes──────────────┐
                                 │ no: fix                            │
                                 ▼                                    ▼
                             review 2 ──► fix / fold / escalate ──► write plan ──► plan review ──► fix ──► /codex-use
```

## Step 0. Entry

1. **Full or skinny? Ask first, before anything else.** Use AskUserQuestion
   with two options: "Full loop" (up to 2 Opus spec reviews, a plan review,
   then Codex) and "Skinny loop" (1 Sonnet spec review, one fix round, plan,
   then Codex). Skip the question only if the user already said "full" or
   "skinny" when invoking. Never pick the mode yourself, with one exception:
   if nobody can answer (headless or unattended run, no AskUserQuestion), run
   **full** and say in the Step 6 report that it defaulted.
   **Risk check (skinny only):** once the spec is written, if it touches auth
   or permissions, an external send path, data loss, a schema or migration,
   or secrets, say so in one line before Step 2 and ask: stay skinny or
   switch to full. The user decides; never switch on your own.
2. **Spec or idea?** If the user names a spec on disk (or one was just written
   this session), skip Step 1. Otherwise start at Step 1.
3. **Consent is covered.** If your setup asks before each review
   round, invoking this skill and picking the mode is that consent. Full
   pre-approves exactly 3 Opus review passes (2 spec + 1 plan); skinny
   pre-approves exactly 1 Sonnet review pass. Say it in one line, e.g.
   "Running guy-loop (full): up to 2 Opus reviews on the spec, 1 on the plan, then Codex."
   (that line is also the required Opus reason) or
   "Running guy-loop (skinny): 1 Sonnet review on the spec, one fix round, plan, then Codex."
4. **Collect the review inputs once** (reused every round): the user's locked
   decisions verbatim, the out-of-scope list, and facts you verified against
   the real system (claim + file:line or command + output).
5. **Worktree.** If the spec or plan lives in a git repo, use your
   worktree skill if you have one, otherwise
   `git worktree add ../<repo>-<task> -b <branch>`, before writing to it. Codex must run inside that worktree.

## Step 1. Write the spec

Invoke `superpowers:brainstorming` and follow it: questions with the user, then the
written design document (in a repo: `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`
unless the project has its own specs folder).

Two adjustments inside guy-loop:
- **Skip brainstorming's builder-check subagent.** The Step 2 reviews replace
  it and are already part of the dispatch budget.
- **Its hard gate is the draft approval.** The user approves the draft spec here,
  then the rest of the loop runs without stopping until a Blocker, a Major
  that's the user's call, or the Codex launch dialog. Do NOT follow brainstorming's
  "next invoke writing-plans" handoff; go to Step 2.

## Step 2. Spec review — up to 2 rounds (full) or 1 round (skinny)

**Skinny loop:** exactly one round, by a fresh Sonnet agent:

```
Agent(model: "sonnet", subagent_type: "general-purpose", name: "spec-review-skinny",
      prompt: <reviewer brief below>)
```

Then one fix round. Triage per the adversarial-review Loop: verify checkable
facts first, then fix Blockers and Majors, fold in Minors, record deferred
Minors in the spec. There is no second reviewer to rule on disputes, so
disputed findings (the claim + your evidence) and the reviewer's judgment-call
Hard Questions go to the user, by AskUserQuestion or in the Step 5 pre-launch
message, and are listed in the Step 6 report. A Major you'd rather not fix is
the user's call: list it. A Blocker you can't fix with confidence stops the
loop: show it to the user and wait. No second review, whatever the verdict.
Then go to Step 3.

**Full loop:** for each round, dispatch a **new** agent (never SendMessage a previous
reviewer — fresh context is the point; do not reuse a reviewer to save a spawn):

```
Agent(model: "opus", subagent_type: "general-purpose", name: "spec-review-<n>",
      prompt: <reviewer brief below>)
```

After each round, triage per the adversarial-review Loop: fix Blockers and
Majors, fold in Minors, record deferred Minors in the spec.

- Round 1 verdict **SHIP IT** → skip round 2, go to Step 3.
- Round 1 **NOT READY** → fix, then round 2. Its brief carries round 1's
  findings, what you changed and where, and every deferral or dispute.
- After round 2, **stop reviewing**. Fold in Minors. A Major you'd rather not
  fix is the user's call: list it, don't defer it yourself. A remaining
  **Blocker** stops the loop: show it to the user and wait.

## Step 3. Write the implementation plan

Invoke `superpowers:writing-plans` with the reviewed spec. Save the plan next
to the spec (`<spec-name>-plan.md`) unless the project already has a plans
folder. The plan should list slices Codex can build and check one at a time.
Skip writing-plans' Execution Handoff (its "which execution approach?" question
and its subagent-driven-development header line): the build is Step 5, Codex.

## Step 4. Plan review — 1 round (full loop only)

**Skinny loop: skip this step** and go to Step 5.

One new Opus agent (`name: "plan-review"`), same brief. Hand it **both** the
plan and the reviewed spec, and tell it to also check that the plan covers the
whole spec. Fix Blockers and Majors, fold in Minors. No second round. A
Blocker you can't fix with confidence → show it to the user and wait.

## Step 5. Build with Codex

Invoke `codex-use` in build mode, pointing it at the plan and spec inside the
worktree. codex-use asks the user for model and effort; that dialog is the
checkpoint. If Majors are still waiting on the user, ask about them in the same
message before launching. If preflight shows Codex is logged out or out of
credit, stop and tell the user. Don't switch to a Claude builder on your own.

## Build reviews (rule 2026-11-12, Guy)

- After each build slice: exactly **one `/code-review`** on the slice's diff.
  Effort `high` for slices where a bug is silent and costly (schema, migration,
  unattended collector, secrets, cron, a guard that filters text onto a page);
  `medium` for renderer, export, docs and command-text slices. Fix, verify, move on.
- **Who runs it (Guy, 2026-11-27):** a fresh Sonnet agent per task (or per group
  of small tasks), dispatched as each Codex commit lands. The agent reviews the
  diff ITSELF against the code-review checklist; it must NOT invoke the
  `/code-review` skill. That skill forks in the background and its result goes to
  the main session, so a worker that calls it goes idle and never reports (lost
  6 h on 2026-11-27).
- **Never an adversarial review per slice.** The adversarial-review skill is for
  the spec and plan rounds above, and for one optional pass over the whole
  branch at the end, only when Guy asks for it.
- Mechanical backstop: the PreToolUse hook `~/.claude/helpers/adversarial-gate.cjs`
  denies the `adversarial-review` skill and any Agent brief that asks for one
  unless `~/.claude/adversarial-review.ok` exists and is under 6 hours old. Only
  Guy creates it (`! touch ~/.claude/adversarial-review.ok` from his prompt).
  So before Step 2 (and again before Step 4 if more than 6 hours passed) ask
  Guy to open the gate; never touch the file yourself, never reword a brief to
  slip past the hook.
- Why: on 2026-11-12 the organic-comments build ran a full adversarial review
  after every one of 4 slices (8 passes, ~150 dispatches in the session) because
  the skill's old trigger text said "use after each phase". Guy: "/code-review is
  good enough" and "make sure it won't happen again without my asking".

## Step 6. Report

Keep it short: the mode, spec path, verdicts per round, what changed, deferrals and open
user's-call items, the plan path, and the Codex run id/status. Offer
`/code-review` on the result once Codex finishes. Don't start it unasked.
In skinny, say plainly that the fixes and the plan were not reviewed, and give
the single verdict.

## Reviewer brief (fill every field)

```
GOAL: Adversarial review of <spec|plan> at <absolute path>. Round <n> of guy-loop.
CONTRACT: Read ~/.claude/skills/adversarial-review/SKILL.md and follow it
  exactly. You are the dispatched reviewer: do not dispatch further reviewers.
  Do not recommend or launch a panel.
SEAT MODEL: dispatched on <opus (full)|sonnet (skinny)>, user chose it via the
  guy-loop mode question; main session is <opus|fable>.
ARTIFACT: <path(s)>. Read the files themselves, not a summary.
  (Plan review: also <spec path>; check the plan covers the spec.)
LOCKED DECISIONS (verbatim): ...
OUT OF SCOPE: ...
ALREADY VERIFIED (bare evidence; re-verify, don't re-flag): ...
PRIOR ROUNDS (round 2 only): findings, fixes with locations, deferrals, disputes.
DON'T: edit any file. Don't consult an advisor model. If a command fails twice
  with the same error, stop and report.
REPORT: the full adversarial-review output (Findings, Hard Questions, Seeds
  checked, Carried forward, Verdict, Seat model). SEND it to the main session
  with SendMessage before finishing. The task is not done until it's sent.
```

Never put your reasons for why the artifact is good in the brief. Evidence only.

## Rules

- Hard cap: full = 3 review dispatches total (2 spec + 1 plan); skinny = 1.
  The user's explicit "do another round" is the only way to add one. An
  extra skinny round is a fresh Sonnet agent unless the user names a model.
- Full: every reviewer is `model: "opus"`. Skinny: the one reviewer is
  `model: "sonnet"`. Always passed explicitly, always freshly spawned.
- Fixing findings is main-session work if it's ≤~5 edits to files already in
  context. Bigger rewrites go to a worker agent (e.g. Sonnet) with a full brief: goal, files, constraints, how to report.
- Never relay a reviewer's verdict without reading its findings yourself.
- Watch for silence: if a reviewer goes idle with no SendMessage, read its
  output and ask it once for the report.

## Red flags

| Thought | Reality |
|---|---|
| "Round 2 is the same reviewer, I'll just SendMessage it" | Fresh agent every round. The skill's rule. |
| "Round 2 still found Majors, one more round" | Cap is 2. Majors go to the user as their call. |
| "Plan is simple, skip its review" | In the full loop the plan review is mandatory. Only skinny skips it, and only because the user picked skinny. |
| "This change is small, I'll just run skinny" | Ask. The user picks the mode every time unless they named it. |
| "Skinny review was NOT READY, one more round" | Skinny is 1 review + 1 fix round. More only on the user's explicit ask. |
| "Codex is out, I'll have Sonnet build it" | Stop and ask the user. |
| "I'll self-review the plan, I wrote it" | Author review never counts. Full: dispatch the plan review. Skinny: no plan review at all, and no self-review in its place. |
| "The user approved the draft, the reviews can wait" | Approval starts the reviews, it doesn't replace them. |
| "Brainstorming says invoke writing-plans now" | Not inside guy-loop. Spec reviews come first. |
