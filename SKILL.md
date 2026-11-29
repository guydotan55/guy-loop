---
name: guy-loop
description: A spec-to-build loop with two modes, asked first. Full loop - brainstorms the spec with the user (AskUserQuestion, hard "grill me" questions mixed in), user approves the draft, then adversarial-review rounds on the spec (a fresh Opus agent each round) until a round finds no Blocker or Major, writes the implementation plan, runs 1 adversarial-review on the plan (fresh Opus agent), then hands the build to Codex via codex-use. Skinny loop - a few short AskUserQuestions to confirm understanding, writes the spec (no draft approval), a risk check that can offer a switch to full, 1 adversarial-review round by a fresh Opus agent, one fix round, the plan (not reviewed), then Codex via codex-use. Use when the user says "/guy-loop", "guy-loop", "let's do our loop", "run the loop on this spec/idea", or "spec it, review it, plan it, then codex it". If a spec already exists, asks the mode, then starts at the review step.
---

# guy-loop

Idea → pick the mode → spec → reviewed spec → plan → reviewed plan (full only)
→ Codex build. The main session is the author and fixes findings between
rounds. Every reviewer is a freshly spawned Opus agent, so none has seen an
earlier round's reasoning.

| | Full loop | Skinny loop |
|---|---|---|
| Writing the spec | brainstorm + grill me (AskUserQuestion) | 2-4 short AskUserQuestions |
| Draft approval | yes | no |
| Risk check | — | yes, can offer a switch to full |
| Spec reviews | fresh Opus each round until a round finds no Blocker or Major; ask the user after round 4 | exactly 1, fresh Opus |
| Plan review | 1, fresh Opus | none |
| Build | Codex via codex-use | Codex via codex-use |

Requires [superpowers](https://github.com/obra/superpowers) (`brainstorming`,
`writing-plans`), [adversarial-review](https://github.com/guydotan55/adversarial-review)
and [codex-use](https://github.com/guydotan55/codex-use).

**Reference files** (read when the step says so):
- [references/reviewer-brief.md](references/reviewer-brief.md) — the brief for every review dispatch.
- [references/build-reviews.md](references/build-reviews.md) — code reviews during the Codex build, and the review gate.
- [references/red-flags.md](references/red-flags.md) — thoughts that mean you're drifting off the loop.

## Step 0. Entry

1. **Full or skinny? Ask first, before anything else, including the spec.**
   One AskUserQuestion: "Full loop" (brainstorm + grill me, Opus spec reviews
   until clean, a plan review, then Codex) or "Skinny loop" (a few quick
   questions, 1 Opus spec review, one fix round, plan, then Codex). Skip it
   only if the user already said "full" or "skinny". Never pick the mode
   yourself, except: if nobody can answer (headless or unattended run), run
   **full** and say in the Step 6 report that it defaulted.
2. **Spec or idea?** If the user names a spec on disk (or one was just written
   this session), skip Step 1; skinny still runs its risk check.
3. **Consent.** Picking the mode pre-approves the reviews: full = up to 4 Opus
   spec rounds + 1 Opus plan review (a 5th spec round onward needs the user's
   yes); skinny = exactly 1 Opus review. Say it in one line, e.g.
   "Running guy-loop (full): Opus spec reviews until clean (I'll ask after round 4), 1 on the plan, then Codex."
   That line is also the required Opus reason.
4. **Collect the review inputs once** (reused every round): the user's locked
   decisions verbatim, the out-of-scope list, and facts you verified against
   the real system (claim + file:line or command + output).
5. **Worktree.** If the spec or plan lives in a git repo, use your worktree
   skill if you have one, otherwise `git worktree add ../<repo>-<task> -b <branch>`,
   before writing to it. Codex must run inside that worktree.
6. Read [references/red-flags.md](references/red-flags.md) once.

## Step 1. Write the spec

Save it in a repo at `docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`
unless the project has its own specs folder.

**Full: brainstorm + grill me.** Invoke `superpowers:brainstorming` and follow
it, asking every question with AskUserQuestion. Mix "grill me" questions into
the brainstorm as you go, not as a separate round: challenge the user's
assumptions, ask what happens when it fails or the input is empty or messy,
who could misuse it, what it must never do, and what is truly out of scope.
Keep each question short and plain. Inside guy-loop:
- Skip brainstorming's builder-check subagent; the Step 2 reviews replace it.
- Its hard gate is the **draft approval**. After it the loop runs without
  stopping until a Blocker, a Major that's the user's call, the round-4
  question, or the Codex launch dialog. Ignore brainstorming's "next invoke
  writing-plans" handoff; go to Step 2.

**Skinny: quick check, then write.** Don't invoke brainstorming. One
AskUserQuestion call with 2-4 short questions that confirm the goal, the scope
edges and anything you'd otherwise guess. Write a short spec. **No draft
approval**: the questions replace it. Then the risk check:

- **Risk check.** If the spec touches auth or permissions, an external send
  path (messages, email), data loss, a schema or migration, or secrets, say so
  in one line and ask: stay skinny or switch to full. The user decides; never
  switch on your own. A switch runs the **full loop from Step 2 to the end**
  (the brainstorm, grill and draft approval are skipped because the spec
  exists). Not risky → Step 2 (skinny).

## Step 2. Spec review

Read [references/reviewer-brief.md](references/reviewer-brief.md) and
[references/build-reviews.md](references/build-reviews.md) (review gate) first.
Every round dispatches a **new** Opus agent; never SendMessage a previous
reviewer:

```
Agent(model: "opus", subagent_type: "general-purpose", name: "spec-review-<n>",
      prompt: <reviewer brief>)
```

After every round, triage per the adversarial-review Loop: verify checkable
facts first, fix Blockers and Majors, fold in Minors, record deferred Minors
in the spec. Judgment-call Hard Questions go to the user by AskUserQuestion.

**Full: review until clean.**
- A round with **no Blocker and no Major** (Minors only, or SHIP IT) is clean:
  fold in its Minors and go to Step 3. If the user's answer to an open Hard
  Question changes the spec, run one more round first.
- Not clean → fix, then a new round whose brief carries every prior round's
  findings, fixes with locations, deferrals and disputes.
- **Round 4 still not clean → ask the user**: one more round, or stop and take
  the remaining Majors as their call. Ask again after every further round that
  isn't clean.

**Skinny: one round, one fix round.** With no second reviewer, disputed
findings (claim + your evidence) go to the user along with the Hard Questions,
by AskUserQuestion or in the Step 5 pre-launch message, and are listed in the
Step 6 report. No second review, whatever the verdict.

Both modes: a Major you'd rather not fix is the user's call, so list it. A
Blocker you can't fix with confidence stops the loop: show it and wait.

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
round. A Blocker you can't fix with confidence → show it and wait.

## Step 5. Build with Codex

Invoke `codex-use` in build mode, pointing it at the plan and spec inside the
worktree. Its model and effort dialog is the checkpoint. If Majors are still
waiting on the user, ask about them in the same message before launching. If
preflight shows Codex is logged out or out of credit, stop and tell the user;
don't switch to a Claude builder. Code reviews during the build follow
[references/build-reviews.md](references/build-reviews.md).

## Step 6. Report

Short: the mode (and any skinny→full switch or headless default), spec path,
verdicts per round, what changed, deferrals and open user's-call items, the
plan path, and the Codex run id/status. Offer `/code-review` on the result
once Codex finishes; don't start it unasked. In skinny, say plainly that the
draft wasn't approved, the fixes and the plan weren't reviewed, and give the
single verdict.

## Rules

- Full: spec rounds continue until one finds no Blocker or Major; after round
  4 each further round needs the user's yes. Plan review: exactly 1. Skinny:
  exactly 1 review. Only the user's "do another round" adds more.
- Every reviewer is `model: "opus"`, passed explicitly, freshly spawned.
- Never relay a reviewer's verdict without reading its findings yourself.
- Fixing findings is main-session work if it's ≤~5 edits to files already in
  context; bigger rewrites go to a worker agent with a full brief.
- If a reviewer goes idle with no SendMessage, read its output and ask it once
  for the report.
