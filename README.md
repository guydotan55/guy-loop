<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
    <img alt="guy-loop: spec, two independent reviews, a reviewed plan, then one Codex build" src="assets/hero-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Claude Code skill" src="https://img.shields.io/badge/Claude%20Code-skill-C96442">
  <img alt="needs: superpowers, adversarial-review, codex-use" src="https://img.shields.io/badge/needs-superpowers%20%C2%B7%20adversarial--review%20%C2%B7%20codex--use-lightgrey">
</p>

A Claude Code skill that takes an idea through a spec, two independent reviews, a reviewed plan, and then one Codex build. A lighter skinny mode does one review and skips the plan review.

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

Claude brainstorms the spec with you. Once you approve the draft, the loop runs on its own until a Blocker, a Major that is your call, or the Codex launch dialog. If you already have a spec on disk, name it: the loop asks the mode, then starts at the review step.

## Why use it

Handing a one-shot spec straight to a coding agent works until the spec has a hole, and then you pay for the hole in rework. The full loop puts two review checkpoints before the expensive step:

- **Independent spec review.** Up to two rounds, each by a new Opus agent running [adversarial-review](https://github.com/guydotan55/adversarial-review). If round 1 says SHIP IT, round 2 is skipped.
- **A reviewed plan.** The plan is written from the reviewed spec, then reviewed once more by another fresh agent that also checks the plan covers the whole spec.
- **One build.** Only then does [codex-use](https://github.com/guydotan55/codex-use) hand the plan to Codex, in a worktree.

The main session stays the author: it fixes findings between rounds. Reviewers only read and report.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/before-after-dark.svg">
  <img alt="Comparison of a one-shot spec sent straight to the builder versus guy-loop with two reviews and a reviewed plan" src="assets/before-after-light.svg" width="100%">
</picture>

## Full or skinny

The loop asks first which mode to run:

- **Full loop** (below): up to 2 Opus spec reviews, a plan, 1 Opus plan review, then Codex. Max 3 review passes.
- **Skinny loop**: 1 spec review by a fresh Sonnet agent, one fix round, the plan (not reviewed), then Codex. 1 review pass. For small or low-risk changes.

Say `/guy-loop skinny ...` or `/guy-loop full ...` to skip the question.

## Workflow (full loop)

```mermaid
flowchart TD
    A["Idea"] --> B["Write spec (superpowers:brainstorming)"]
    B --> C["You approve the draft"]
    C --> D["Review 1: fresh Opus agent"]
    D -->|SHIP IT| G["Write plan (superpowers:writing-plans)"]
    D -->|NOT READY: fix| E["Review 2: fresh Opus agent"]
    E --> F["Fix, fold in Minors, escalate Majors you won't fix"]
    F --> G
    G --> H["Plan review: fresh Opus agent"]
    H --> I["Fix, fold in Minors"]
    I --> J["Codex build via codex-use"]
```

## Why fresh reviewers

Every review is a newly spawned agent. No reviewer sees an earlier round's reasoning, only the artifact and an evidence-only brief: your locked decisions, the out-of-scope list, facts already verified, and (in round 2) what was found and what changed. A reviewer that has read its own earlier verdict tends to defend it; a fresh one has nothing to defend. So the skill never sends a message to a previous reviewer, and the brief never contains reasons the artifact is good.

## The caps

- **Max 3 review passes** in the full loop: 2 on the spec, 1 on the plan. The skinny loop runs exactly 1 (Sonnet) and no plan review.
- Round 2 happens only if round 1 was NOT READY.
- Full loop: the plan review is mandatory; only spec round 2 is conditional.
- After round 2, reviewing stops. A Major you would rather not fix is your call, listed rather than deferred. A remaining Blocker stops the loop and waits for you.
- Only your explicit "do another round" adds a pass.

Why: review has diminishing returns, and every pass costs Opus tokens and time. The cap keeps the loop from turning into an open-ended review cycle.

## Requirements

- Claude Code
- [superpowers](https://github.com/obra/superpowers), [adversarial-review](https://github.com/guydotan55/adversarial-review) and [codex-use](https://github.com/guydotan55/codex-use) installed as skills
- Codex CLI, logged in (see codex-use for details)
- Access to Opus for the full loop's reviewer agents (skinny uses Sonnet)
- A worktree skill if you have one; otherwise `git worktree add ../<repo>-<task> -b <branch>` is used

If you install somewhere other than `~/.claude/skills/guy-loop`, the reviewer brief still expects adversarial-review at `~/.claude/skills/adversarial-review/SKILL.md`.

## How it works

Step 0 asks full or skinny, then collects the review inputs once (decisions, out-of-scope, verified facts) and sets up the worktree. Step 1 writes the spec. Steps 2 and 4 dispatch the reviewers (skinny: one Sonnet reviewer in Step 2, and Step 4 is skipped). Step 3 writes the plan. Step 5 launches Codex through codex-use, whose model and effort dialog is the checkpoint. Step 6 reports spec path, verdicts, changes, open items and the Codex run id. Everything is in [SKILL.md](SKILL.md).

## Safety

- The build step runs Codex via codex-use **without a sandbox**. Read [codex-use's Safety section](https://github.com/guydotan55/codex-use#safety) before using this skill, and do not run the loop on untrusted repos, specs or plans.
- Invoking the skill pre-approves exactly 3 Opus review passes (full) or 1 Sonnet pass (skinny). Opus reviews cost tokens; the cap is the budget.
- The skinny loop sends the spec's fixes and the plan to Codex without a second review. Use full for anything risky.
- If Codex is logged out or out of credit, the loop stops and asks you. It does not switch to another builder.

See also [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
