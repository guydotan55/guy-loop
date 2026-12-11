---
name: guy-loop
description: A spec-to-build loop with three modes, asked first (Autonomous only when private plugs are set). Full loop - brainstorms the spec with the user (AskUserQuestion, hard "grill me" questions mixed in), writes it, then adversarial-review rounds on the spec (a fresh Opus agent each round) until a round finds no Blocker or Major, writes the implementation plan, runs 1 adversarial-review on the plan (fresh Opus agent), then hands the build to Codex via codex-use. Skinny loop - a few short AskUserQuestions to confirm understanding, writes the spec, a risk check that can offer a switch to full, 1 adversarial-review round by a fresh Opus agent, one fix round, the plan (not reviewed), then Codex via codex-use. Autonomous (plugs only - a consultant skill and an ask-human CLI) - the consultant answers, your-call questions go to the ask-human CLI, Opus reviews, Codex gpt-6.1-sol high; never stops, never merges. No draft approval in any mode. Use when the user says "/guy-loop", "guy-loop", "let's do our loop", "run the loop on this spec/idea", or "spec it, review it, plan it, then codex it". If a spec already exists, asks the mode, then starts at the review step.
---

# guy-loop

Idea → pick the mode → spec → reviewed spec → plan → reviewed plan (full only)
→ Codex build. The main session is the author and fixes findings between
rounds. Every spec and plan reviewer is a freshly spawned Opus agent, so none
has seen an earlier round's reasoning.

| | Full loop | Skinny loop | Autonomous |
|---|---|---|---|
| Writing the spec | brainstorm + grill me (AskUserQuestion) | 2-4 short AskUserQuestions | the consultant answers; your-call questions go to the ask-human CLI |
| Draft approval | no | no | no |
| Risk check | — | yes, can offer a switch to full | the consultant picks full or skinny with it |
| Spec reviews | fresh Opus each round, until a round finds no Blocker or Major | exactly 1, fresh Opus | fresh Opus, as the mode it picked |
| Plan review | 1, fresh Opus | none | as the mode it picked |
| Build | Codex via codex-use (Opus takes over at 90%) | Codex via codex-use (Opus takes over at 90%) | Codex gpt-6.1-sol high, no model question (Opus takes over as [references/autonomous.md](references/autonomous.md) section 8 says) |
| Nobody answers | stop and report | stop and report | never stops; ends with a PR and never merges |

Autonomous is offered only when plugs are set: see
[references/autonomous.md](references/autonomous.md).

Requires [superpowers](https://github.com/obra/superpowers) (`brainstorming`,
`writing-plans`), [adversarial-review](https://github.com/guydotan55/adversarial-review)
and [codex-use](https://github.com/guydotan55/codex-use).

**Reference files** (read when the step says so):
- [references/red-flags.md](references/red-flags.md) — thoughts that mean you're drifting off the loop.
- [references/reviewer-brief.md](references/reviewer-brief.md) — the brief for every review dispatch.
- [references/build-reviews.md](references/build-reviews.md) — per-slice Sonnet reviews during the build (subagent-driven-development's reviewer brief) and the final review at the end of the build.
- [references/opus-fallback.md](references/opus-fallback.md) — the checks before every Codex launch, and the Opus builder that takes over at 90% Codex usage.
- [references/autonomous.md](references/autonomous.md) — plug runs only: the plug file, the consultant, questions through the ask-human CLI, the ledger, Autonomous, builds, irreversible steps, the PR.

## Step 0. Entry

Read [references/red-flags.md](references/red-flags.md) first.

Plugs set? Read [references/autonomous.md](references/autonomous.md) and do its run start before this question (item 1). No plug file, or `SAT_RUNNER_RUN_ID` set: no plugs, so run Step 0 as written.

1. **Full or skinny? Ask first, before anything else, including the spec.**
   One AskUserQuestion: "Full loop" (brainstorm + grill me, Opus spec reviews
   until clean, a plan review, then Codex) or "Skinny loop" (a few quick
   questions, 1 Opus spec review, one fix round, plan, then Codex). Skip it
   only if the user already said "full" or "skinny". Never pick the mode
   yourself.
   A third option, "Autonomous" (the consultant answers, your-call questions
   go to the ask-human CLI, it never stops and never merges), is offered
   only when plugs are set; the question then goes in the chat and through
   the ask-human CLI, never AskUserQuestion (autonomous.md section 5).
   **Nobody to answer** (headless or unattended run, no AskUserQuestion): stop
   at the first question the loop needs answered, including this one, and
   report what you were about to ask. This holds unless plugs are set
   (autonomous.md). Never answer for the user.
2. **Spec or idea?** If the user names a spec on disk (or one was just written
   this session), skip Step 1; skinny still runs its risk check.
3. **Consent.** Picking the mode pre-approves the reviews: full = Opus spec
   rounds until clean + 1 Opus plan review; skinny = exactly 1 Opus review.
   Say it in one line, which is also the required Opus reason:
   "Running guy-loop (full): Opus spec reviews until a round is clean, 1 on the plan, then Codex." or
   "Running guy-loop (skinny): quick questions, 1 Opus review on the spec, one fix round, plan, then Codex."
4. **Collect the review inputs** (reused every round): the out-of-scope list
   and facts you verified against the real system (claim + file:line or
   command + output). Locked decisions are collected after Step 1 and grow
   every round (see Step 2).
5. **Worktree.** If the spec or plan lives in a git repo, use your worktree
   skill if you have one, otherwise `git worktree add ../<repo>-<task> -b <branch>`,
   before writing to it. Codex must run inside that worktree.

## Step 1. Write the spec

Save it in a repo at `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`
unless the project has its own specs folder. **Neither mode has a draft
approval**: the questions replace it. After writing, record every question and
answer from this step verbatim as the first locked decisions.

**Full: brainstorm + grill me.** Invoke `superpowers:brainstorming` and follow
it, with these overrides inside guy-loop:
- **Always ask.** Never take its "quick, clear task, just do it" branch.
- **AskUserQuestion for every question.** This overrides its open-question,
  no-menu rule: for an open question, sketch 2-4 likely answers and rely on
  the built-in "Other".
- **Grill as you go.** Mix hard questions into the brainstorm, not as a
  separate round: challenge the user's assumptions, ask what happens when it
  fails or the input is empty or messy, who could misuse it, what it must never
  do, and what is truly out of scope. Short, plain words.
- Skip its builder-check subagent and its draft-approval gate; ignore its
  "next invoke writing-plans" handoff. Write the spec and go to Step 2.

**Skinny: quick check, then write.** Don't invoke brainstorming. One
AskUserQuestion call with 2-4 short questions that confirm the goal, the scope
edges and anything you'd otherwise guess; at most one short follow-up call,
only if an answer is "Other", unclear or contradicts another. Write a short
spec, then the risk check:

- **Risk check.** If the spec touches auth or permissions, an external send
  path (messages, email), data loss, a schema or migration, or secrets, say so
  in one line and ask: stay skinny or switch to full. The user decides; never
  switch on your own. A switch goes **straight to the full loop's Step 2** and
  runs it to the end (no grill); say the full consent line again. Not risky,
  or the user stays → Step 2 (skinny).

## Step 2. Spec review

Read [references/reviewer-brief.md](references/reviewer-brief.md) first.
Every round dispatches a **new** Opus agent; never SendMessage a previous
reviewer:

```
Agent(model: "opus", subagent_type: "general-purpose", name: "spec-review-<n>",
      prompt: <reviewer brief>)
```

**After every round, in both modes:**
1. Triage per the adversarial-review Loop: verify checkable facts first, fix
   Blockers and Majors, fold in Minors, record deferred Minors in the spec.
2. **Ask the user right away** (AskUserQuestion) about each judgment-call Hard
   Question, each Major you'd rather not fix ("fix it" or "leave it"), and, in
   skinny or when nobody can rule on it, each disputed finding (claim + your
   evidence).
3. Add every answer to the locked decisions, verbatim with a one-line mapping.
   A Major the user chose to leave is a locked decision, not an open Major.
4. A Blocker you can't fix with confidence stops the loop: show it and wait.

**Full: review until clean.** A round is **clean** when its Findings have no
Blocker or Major and nothing is UPHELD in its Carried forward (Minors only, or
SHIP IT). Clean → fold in its Minors and go to Step 3, unless a Hard Question
answer or your fact-check changed the spec; then run one more round. Not clean
→ fix, then a new round whose brief carries every prior round's findings,
fixes with locations, deferrals and disputes. There is no round limit.

**Skinny: one round, one fix round.** Steps 1-4 above, then go to Step 3. No
second review, whatever the verdict.

## Step 3. Write the implementation plan

Invoke `superpowers:writing-plans` with the reviewed spec. Save the plan next
to the spec (`<spec-name>-plan.md`) unless the project has a plans folder. It
should list slices Codex can build and check one at a time. Skip
writing-plans' Execution Handoff (its "which execution approach?" question and
its subagent-driven-development header line): the build is Step 5, Codex.

## Step 4. Plan review — 1 round (full only)

Skinny: skip to Step 5. Full: one new Opus agent (`name: "plan-review"`), same
brief, handed **both** the plan and the reviewed spec, also checking the plan
covers the whole spec. Fix Blockers and Majors, fold in Minors. No second
round, so Majors you'd rather not fix and disputed findings go to the user
right away, as in Step 2. A Blocker you can't fix with confidence → show it
and wait.

## Step 5. Build with Codex

If anything is still waiting on the user, ask it in its own AskUserQuestion
first. Then invoke `codex-use` in build mode, pointing it at the plan and spec
inside the worktree; its model and effort dialog is the checkpoint. Read
[references/opus-fallback.md](references/opus-fallback.md) before the first
launch: a clean tree and a usage check come before every slice's launch and
every `--resume`, and each is watched with `--usage-stop 90`.
If preflight shows Codex is logged out, stop and tell the user. Usage ≥ 90%
(5-hour or weekly) or a usage-limit hit → the Opus fallback in
[references/opus-fallback.md](references/opus-fallback.md). (plugs set: autonomous.md section 8).
Opus finishes only the slice it took over; the next slice goes back to Codex
when known usage is under 90% or unknown. Code reviews during the build follow
[references/build-reviews.md](references/build-reviews.md).

## Step 6. Report

Short: the mode (and any skinny→full switch), spec path, verdicts per round,
what changed, the user's decisions, deferrals, the plan path, the Codex
run id/status and any Opus takeover line. Final review (references/build-reviews.md, Final
review) once the build finishes: start it yourself when the run is autonomous or unattended, or when the user said
to run the loop all the way ("all the way", "to the end", "autonomous", "don't wait for me"). Otherwise offer it;
don't start it unasked. Plugs set: [references/autonomous.md](references/autonomous.md) section 12
(no question; fix rounds until no Blocker or Major remains). Skinny or switched runs: say plainly the spec came from
quick questions. Skinny: say the fixes and the plan weren't reviewed and give
the single verdict.

## Rules

- Full: spec rounds continue until one is clean, with no round limit. Plan
  review: exactly 1. Skinny: exactly 1 review. Only the user's "do another
  round" adds more.
- Every spec and plan reviewer is `model: "opus"`, passed explicitly, freshly
  spawned. (Build-slice code reviews follow references/build-reviews.md.)
- Never relay a reviewer's verdict without reading its findings yourself.
- Fixing findings is main-session work if it's ≤~5 edits to files already in
  context; bigger rewrites go to a worker agent with a full brief.
- If a reviewer goes idle without reporting, read its output and ask it once
  for the report.
