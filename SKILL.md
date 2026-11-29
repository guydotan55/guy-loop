---
name: guy-loop
description: A spec-to-build loop with two modes, asked first. Full loop - brainstorms the spec with the user (AskUserQuestion, hard "grill me" questions mixed in), user approves the draft, then adversarial-review rounds on the spec (a fresh Opus agent each round) until a round finds no Blocker or Major, writes the implementation plan, runs 1 adversarial-review on the plan (fresh Opus agent), then hands the build to Codex via codex-use. Skinny loop - a few short AskUserQuestions to confirm understanding, writes the spec (no draft approval), a risk check that can offer a switch to full, 1 adversarial-review round by a fresh Opus agent, one fix round, the plan (not reviewed), then Codex via codex-use. Use when the user says "/guy-loop", "guy-loop", "let's do our loop", "run the loop on this spec/idea", or "spec it, review it, plan it, then codex it". If a spec already exists, asks the mode, then starts at the review step.
---

# guy-loop

Idea → pick the mode → spec → reviewed spec → plan → reviewed plan (full loop
only) → Codex build. The main session is the author: it fixes findings between
rounds. Reviewers are always freshly spawned Opus agents so no reviewer has
seen a previous round's reasoning.

Two modes, chosen first (Step 0):

| | Full loop | Skinny loop |
|---|---|---|
| Writing the spec | brainstorm + grill me (AskUserQuestion) | a few short AskUserQuestions |
| Draft approval | yes | no |
| Risk check | — | yes, can offer a switch to full |
| Spec reviews | fresh **Opus** each round, until a round finds no Blocker or Major (ask the user after round 4) | exactly 1, fresh **Opus** |
| Fix rounds | after each review | 1, after the single review |
| Plan | written | written |
| Plan review | 1, fresh Opus | none |
| Build | Codex via codex-use | Codex via codex-use |

Requires these skills: [superpowers](https://github.com/obra/superpowers)
(`brainstorming`, `writing-plans`),
[adversarial-review](https://github.com/guydotan55/adversarial-review) and
[codex-use](https://github.com/guydotan55/codex-use).

```
                       idea ──► Full or Skinny?
                 ┌──────────────────┴──────────────────┐
               FULL                                  SKINNY
   brainstorm + grill me                    a few short questions
   write spec ──► you approve               write spec (no approval)
                                            risk check ──risky + user picks full──► FULL review loop
   ┌──► spec review (fresh Opus)            spec review (fresh Opus)
   │         │                              one fix round
   │   Blocker or Major? ──no──┐            write plan (no plan review)
   │         │ yes             │                     │
   └──── fix (ask user         ▼                     │
          after round 4)   write plan                │
                           plan review (fresh Opus)  │
                           fix                       │
                                 └────────┬──────────┘
                                          ▼
                                     /codex-use
```

## Step 0. Entry

1. **Full or skinny? Ask first, before anything else, including the spec.**
   Use AskUserQuestion with two options: "Full loop" (brainstorm + grill me,
   Opus spec reviews until clean, a plan review, then Codex) and "Skinny loop"
   (a few quick questions, 1 Opus spec review, one fix round, plan, then
   Codex). Skip the question only if the user already said "full" or "skinny"
   when invoking. Never pick the mode yourself, with one exception: if nobody
   can answer (headless or unattended run, no AskUserQuestion), run **full**
   and say in the Step 6 report that it defaulted.
2. **Spec or idea?** If the user names a spec on disk (or one was just written
   this session), skip Step 1 (skinny still runs its risk check). Otherwise
   start at Step 1.
3. **Consent is covered.** If your setup asks before each review round,
   invoking this skill and picking the mode is that consent. Full
   pre-approves up to 4 Opus spec-review rounds plus 1 Opus plan review; a
   5th spec round and beyond needs the user's yes (Step 2). Skinny
   pre-approves exactly 1 Opus review. Say it in one line, e.g.
   "Running guy-loop (full): Opus spec reviews until clean (I'll ask after round 4), 1 on the plan, then Codex."
   or "Running guy-loop (skinny): quick questions, 1 Opus review on the spec, one fix round, plan, then Codex."
   That line is also the required Opus reason.
4. **Collect the review inputs once** (reused every round): the user's locked
   decisions verbatim, the out-of-scope list, and facts you verified against
   the real system (claim + file:line or command + output).
5. **Worktree.** If the spec or plan lives in a git repo, use your
   worktree skill if you have one, otherwise
   `git worktree add ../<repo>-<task> -b <branch>`, before writing to it. Codex must run inside that worktree.

## Step 1. Write the spec

Save it in a repo at `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`
unless the project has its own specs folder.

**Full loop: brainstorm + grill me.** Invoke `superpowers:brainstorming` and
follow it, asking every question with AskUserQuestion. Mix "grill me" questions
into the brainstorm as you go, not as a separate round at the end: challenge
the user's assumptions, ask what happens when it fails or the input is empty
or messy, who could misuse it, what it must never do, and what is truly out of
scope. Keep each question short and plain. Adjustments inside guy-loop:
- **Skip brainstorming's builder-check subagent.** The Step 2 reviews replace
  it and are already part of the dispatch budget.
- **Its hard gate is the draft approval.** The user approves the draft spec,
  then the rest of the loop runs without stopping until a Blocker, a Major
  that's the user's call, the round-4 question, or the Codex launch dialog.
  Do NOT follow brainstorming's "next invoke writing-plans" handoff; go to
  Step 2.

**Skinny loop: quick check, then write.** Do not invoke brainstorming. Ask one
AskUserQuestion call with 2-4 short questions that confirm you understood the
goal, the scope edges and anything you would otherwise guess. Then write a
short spec. **No draft approval**: the questions replace it. Then run the risk
check:

- **Risk check.** If the spec touches auth or permissions, an external send
  path (messages, email), data loss, a schema or migration, or secrets, say so
  in one line and ask: stay skinny or switch to full. The user decides; never
  switch on your own. A switch moves the run into the **full loop from Step 2
  to the end** (spec reviews until clean, plan, plan review, Codex); the
  brainstorm, grill and draft approval are skipped because the spec exists.
  Not risky → Step 2 (skinny).

## Step 2. Spec review

Every round dispatches a **new** Opus agent (never SendMessage a previous
reviewer — fresh context is the point; do not reuse a reviewer to save a spawn):

```
Agent(model: "opus", subagent_type: "general-purpose", name: "spec-review-<n>",
      prompt: <reviewer brief below>)
```

**Full loop: review until clean.** After each round, triage per the
adversarial-review Loop: verify checkable facts first, fix Blockers and
Majors, fold in Minors, record deferred Minors in the spec. Judgment-call Hard
Questions go to the user by AskUserQuestion; their answers become locked
decisions for the next round.
- A round with **no Blocker and no Major** (Minors only, or SHIP IT) is
  **clean**: fold in its Minors and go to Step 3. If the user's answer to an
  open Hard Question changes the spec, run one more round first.
- Not clean → fix, then a new round. Its brief carries every prior round's
  findings, what you changed and where, and every deferral or dispute.
- **Round 4 still not clean → stop and ask the user** (AskUserQuestion): one
  more round, or stop here and take the remaining Majors as their call. Ask
  again after every further round that is not clean. A Blocker you can't fix
  with confidence stops the loop at any round: show it to the user and wait.

**Skinny loop: exactly one round, then one fix round.** Triage per the
adversarial-review Loop: verify checkable facts first, then fix Blockers and
Majors, fold in Minors, record deferred Minors in the spec. There is no second
reviewer to rule on disputes, so disputed findings (the claim + your evidence)
and the reviewer's judgment-call Hard Questions go to the user, by
AskUserQuestion or in the Step 5 pre-launch message, and are listed in the
Step 6 report. A Major you'd rather not fix is the user's call: list it. A
Blocker you can't fix with confidence stops the loop: show it to the user and
wait. No second review, whatever the verdict. Then go to Step 3.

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
  So before Step 2 (and again before any later review round if more than 6 hours passed) ask
  Guy to open the gate; never touch the file yourself, never reword a brief to
  slip past the hook.
- Why: on 2026-11-12 the organic-comments build ran a full adversarial review
  after every one of 4 slices (8 passes, ~150 dispatches in the session) because
  the skill's old trigger text said "use after each phase". Guy: "/code-review is
  good enough" and "make sure it won't happen again without my asking".

## Step 6. Report

Keep it short: the mode (and any skinny→full switch), spec path, verdicts per
round, what changed, deferrals and open user's-call items, the plan path, and
the Codex run id/status. Offer `/code-review` on the result once Codex
finishes. Don't start it unasked. In skinny, say plainly that the spec draft
was not approved, the fixes and the plan were not reviewed, and give the
single verdict.

## Reviewer brief (fill every field)

```
GOAL: Adversarial review of <spec|plan> at <absolute path>. Round <n> of guy-loop (<full|skinny>).
CONTRACT: Read ~/.claude/skills/adversarial-review/SKILL.md and follow it
  exactly. You are the dispatched reviewer: do not dispatch further reviewers.
  Do not recommend or launch a panel.
SEAT MODEL: dispatched on opus, user chose it via the guy-loop mode question;
  main session is <opus|fable>.
ARTIFACT: <path(s)>. Read the files themselves, not a summary.
  (Plan review: also <spec path>; check the plan covers the spec.)
LOCKED DECISIONS (verbatim): ...
OUT OF SCOPE: ...
ALREADY VERIFIED (bare evidence; re-verify, don't re-flag): ...
PRIOR ROUNDS (round 2+ only): findings from ALL prior rounds, fixes with
  locations, deferrals, disputes.
DON'T: edit any file. Don't consult an advisor model. If a command fails twice
  with the same error, stop and report.
REPORT: the full adversarial-review output (Findings, Hard Questions, Seeds
  checked, Carried forward, Verdict, Seat model). SEND it to the main session
  with SendMessage before finishing. The task is not done until it's sent.
```

Never put your reasons for why the artifact is good in the brief. Evidence only.

## Rules

- Full: spec rounds continue until one finds no Blocker or Major; after round
  4 every further round needs the user's yes. Plan review is exactly 1 round.
  Skinny: exactly 1 review. The user's explicit "do another round" is the
  only other way to add one.
- Every reviewer is `model: "opus"`, passed explicitly, always freshly spawned.
- Fixing findings is main-session work if it's ≤~5 edits to files already in
  context. Bigger rewrites go to a worker agent (e.g. Sonnet) with a full brief: goal, files, constraints, how to report.
- Never relay a reviewer's verdict without reading its findings yourself.
- Watch for silence: if a reviewer goes idle with no SendMessage, read its
  output and ask it once for the report.

## Red flags

| Thought | Reality |
|---|---|
| "Next round is the same reviewer, I'll just SendMessage it" | Fresh agent every round. The skill's rule. |
| "Round 4 still found Majors, I'll just keep going" | Ask the user after round 4 and after every round after that. |
| "Only Minors left, but one more round to be safe" | Minors only = clean. Fold them in and go to the plan. |
| "Plan review found Majors, one more plan round" | Plan review is 1 round. Fix, and list any Major you won't fix as the user's call. |
| "Plan is simple, skip its review" | In the full loop the plan review is mandatory. Only skinny skips it, and only because the user picked skinny. |
| "This change is small, I'll just run skinny" | Ask. The user picks the mode every time unless they named it. |
| "I'll write the spec first, then ask the mode" | The mode comes first; it decides how the spec is written. |
| "Skinny needs a draft approval too" | No. The quick questions replace it. |
| "Skinny review was NOT READY, one more round" | Skinny is 1 review + 1 fix round. More only on the user's explicit ask. |
| "The skinny spec is risky, I'll switch to full" | Say why in one line and ask. The user switches, never you. |
| "Codex is out, I'll have Sonnet build it" | Stop and ask the user. |
| "I'll self-review the plan, I wrote it" | Author review never counts. Full: dispatch the plan review. Skinny: no plan review at all, and no self-review in its place. |
| "The user approved the draft, the reviews can wait" | Approval starts the reviews, it doesn't replace them. |
| "Brainstorming says invoke writing-plans now" | Not inside guy-loop. Spec reviews come first. |
