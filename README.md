<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
    <img alt="guy-loop: spec, independent reviews until clean, a reviewed plan, then one Codex build" src="assets/hero-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Claude Code skill" src="https://img.shields.io/badge/Claude%20Code-skill-C96442">
  <img alt="needs: superpowers, adversarial-review, codex-use" src="https://img.shields.io/badge/needs-superpowers%20%C2%B7%20adversarial--review%20%C2%B7%20codex--use-lightgrey">
</p>

A Claude Code skill that takes an idea through a spec, independent reviews until the spec is clean, a reviewed plan, and then one Codex build. A lighter skinny mode asks a few quick questions, does one review and skips the plan review.

## Quick start

```
git clone https://github.com/guydotan55/guy-loop ~/.claude/skills/guy-loop
```

Install the three skills it depends on:

- [superpowers](https://github.com/obra/superpowers) (`brainstorming` and `writing-plans`)
- [adversarial-review](https://github.com/guydotan55/adversarial-review)
- [codex-use](https://github.com/guydotan55/codex-use)

Then, in a Claude Code session inside a git repo:

```
/guy-loop add CSV export to the reports page
```

Claude first asks full or skinny. In full, it brainstorms the spec with you and grills you with hard questions along the way. In skinny, it asks a few quick questions. Either way it then writes the spec and carries on without a draft approval, stopping only for your calls (a Major you might not want fixed, a hard question, a Blocker) and the Codex launch dialog. With nobody around to answer, it stops and reports instead of guessing. If you already have a spec on disk, name it: the loop asks the mode, then starts at the review step.

## Why use it

Handing a one-shot spec straight to a coding agent works until the spec has a hole, and then you pay for the hole in rework. The full loop puts review checkpoints before the expensive step:

- **Independent spec review, until clean.** Each round is a new Opus agent running [adversarial-review](https://github.com/guydotan55/adversarial-review). Rounds continue until one finds no Blocker or Major, with no round limit. Your answers along the way are handed to every later reviewer so they aren't re-raised.
- **A reviewed plan.** The plan is written from the reviewed spec, then reviewed once more by another fresh agent that also checks the plan covers the whole spec.
- **One build.** Only then does [codex-use](https://github.com/guydotan55/codex-use) hand the plan to Codex, in a worktree.

The main session stays the author: it fixes findings between rounds. Reviewers only read and report.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/before-after-dark.svg">
  <img alt="Comparison of a one-shot spec sent straight to the builder versus guy-loop with reviews until clean and a reviewed plan" src="assets/before-after-light.svg" width="100%">
</picture>

## Full or skinny

The loop asks first which mode to run:

- **Full loop** (below): brainstorm + grill me, the spec, Opus spec reviews until a round finds no Blocker or Major, a plan, 1 Opus plan review, then Codex.
- **Skinny loop**: a few quick questions, the spec, a risk check, 1 spec review by a fresh Opus agent, one fix round, the plan (not reviewed), then Codex. For small or low-risk changes. If the risk check finds the spec touches logins, sending, data loss, a schema or secrets, it offers to switch to full; you decide.

Say `/guy-loop skinny ...` or `/guy-loop full ...` to skip the question.

If you set up the optional plugs, the question offers a third mode, Autonomous: see [Autonomous mode](#autonomous-mode-optional-plugs). Without plugs nothing changes.

## Workflow

```mermaid
flowchart TD
    A["Idea"] --> M{"Full or skinny?"}
    M -->|Full| B["Brainstorm + grill me (AskUserQuestion)"]
    B --> C["Write spec"]
    C --> D["Spec review: new fresh Opus agent"]
    D --> X{"Blocker or Major?"}
    X -->|Yes| E["Fix; ask you about Majors you might leave"]
    E --> D
    X -->|No| G["Write plan (superpowers:writing-plans)"]
    G --> H["Plan review: fresh Opus agent"]
    H --> I["Fix, fold in Minors"]
    I --> J["Codex build via codex-use"]
    M -->|Skinny| Q["A few quick questions"]
    Q --> S["Write spec"]
    S --> R{"Risky?"}
    R -->|"Yes, you pick full"| D
    R -->|"No, or you stay skinny"| SR["Spec review: fresh Opus agent"]
    SR --> SF["One fix round"]
    SF --> SP["Write plan (no plan review)"]
    SP --> J
```

## Why fresh reviewers

Every review is a newly spawned agent. No reviewer sees an earlier round's reasoning, only the artifact and an evidence-only brief: your locked decisions, the out-of-scope list, facts already verified, and (from round 2 on) what every earlier round found and what changed. A reviewer that has read its own earlier verdict tends to defend it; a fresh one has nothing to defend. So the skill never sends a message to a previous reviewer, and the brief never contains reasons the artifact is good.

## The limits

- **Full loop:** spec rounds continue until one finds no Blocker or Major. Minors alone count as clean. There is no round limit. The plan review is exactly 1 round and is mandatory.
- **Skinny loop:** exactly 1 spec review and no plan review.
- A Major the author would rather not fix is asked to you right away; if you leave it, later reviewers are told so. A Blocker the author can't fix stops the loop and waits for you.
- Only your explicit "do another round" adds a pass beyond these.

Why: a spec with a known Blocker or Major shouldn't reach the builder. Note the trade-off: a reviewer built to assume the artifact is broken can keep finding something, so a full run can take many rounds and a lot of Opus tokens.

## Requirements

- Claude Code
- [superpowers](https://github.com/obra/superpowers), [adversarial-review](https://github.com/guydotan55/adversarial-review) and [codex-use](https://github.com/guydotan55/codex-use) installed as skills
- Codex CLI, logged in (see codex-use for details)
- Access to Opus for the reviewer agents
- A worktree skill if you have one; otherwise `git worktree add ../<repo>-<task> -b <branch>` is used

If you install somewhere other than `~/.claude/skills/guy-loop`, the reviewer brief still expects adversarial-review at `~/.claude/skills/adversarial-review/SKILL.md`.

## How it works

Step 0 asks full or skinny, collects the out-of-scope list and verified facts, and sets up the worktree; your answers become locked decisions from Step 1 on and grow every round. Step 1 writes the spec (full: brainstorm + grill me; skinny: quick questions and a risk check; no draft approval in either). Steps 2 and 4 dispatch the reviewers (skinny: one Opus reviewer in Step 2, and Step 4 is skipped). Step 3 writes the plan. Step 5 launches Codex through codex-use (Opus takes over at 90%), whose model and effort dialog is the checkpoint. Step 6 reports spec path, verdicts, changes, open items and the Codex run id. Everything is in [SKILL.md](SKILL.md).

## Autonomous mode (optional plugs)

For runs you start and walk away from. It needs two things you provide yourself, named in a private plug file, `~/.claude/guy-loop.local.md`:

```
consultant: <a consultant skill that answers the loop's questions>
consultant_register: <its register command; the run id is appended>
ask_human: <an ask-human CLI that sends questions to a chat app and returns the answers>
privacy_terms: <a private file, one exact term per line, never to be pushed>
```

With both `consultant` and `ask_human` set:

- Every question goes out twice at once: through the ask-human CLI (a poll in the chat app) and in the Claude session. Whichever answer comes first counts. Attended, the session copy is the AskUserQuestion dialog; Autonomous, it is plain chat text (a hook blocks the dialog then).
- The mode question offers a third option, **Autonomous**. After 30 minutes of silence an attended run turns Autonomous too, and tells you so.
- In Autonomous the consultant answers and picks full or skinny with the risk check. Its answers are labelled as the consultant's, with a reason, never written as yours. Questions that are yours to decide (money, sending anything to anyone, deleting real data, public or client text, architecture) go to you as one batch with a 1-hour clock; silence means the consultant's pick is used and marked so.
- Reviews run on Opus, the build on Codex gpt-6.1-sol high, with Opus taking over when Codex runs low, is logged out or fails. Steps that can't be undone wait for your explicit yes.
- It never stops mid-run and never merges: it ends with a PR whose top lists every decision and who made it, and you merge. On a public repo, every push and the PR text are checked against your private terms first.
- The run's state lives in a ledger file written only by `scripts/ledger.py`.

No plug file, `ask_human` without `consultant`, or an unattended runner session (`SAT_RUNNER_RUN_ID` set): the loop runs exactly as described above. The details are in [references/autonomous.md](references/autonomous.md).

## Safety

- The build step runs Codex via codex-use **without a sandbox**. Read [codex-use's Safety section](https://github.com/guydotan55/codex-use#safety) before using this skill, and do not run the loop on untrusted repos, specs or plans.
- Picking full pre-approves Opus spec rounds until one is clean, with no limit, plus 1 plan review; skinny pre-approves 1 Opus review. Opus reviews cost tokens.
- Neither mode asks you to approve the written spec. The skinny loop sends that spec, its fixes and the plan to Codex without a second review. Use full for anything risky.
- If Codex is logged out, the loop stops and asks you. If Codex reaches 90% of its 5-hour or weekly limit, or hits the limit, an Opus builder finishes the build.

See also [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
