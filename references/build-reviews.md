# guy-loop: build reviews

Read this when the builder starts landing commits (Step 5) and before Step 2 (review gate).

## Per-slice review (Guy, 2026-12-02)

After each build slice, ONE fresh **Sonnet** reviewer, using the reviewer brief
from `superpowers:subagent-driven-development` (call it SDD). It replaced the
per-slice `/code-review` because it is built for this exact case: one review per
finished slice, read once, Sonnet-sized.

SDD dir: `~/.claude/plugins/cache/claude-plugins-official/superpowers/<version>/skills/subagent-driven-development/`
(use the newest installed version).

1. **Before the slice is built**, record `BASE` = the commit the builder starts from.
2. **When the slice lands**, build the review package from the worktree:
   `bash <SDD>/scripts/review-package <plan> <BASE> <HEAD>`. It prints the file
   path it wrote (commit list, stat, full diff with context). Never use `HEAD~1`
   as BASE: it drops all but the last commit of a multi-commit slice.
3. **Review**: dispatch a fresh agent, `model: "sonnet"`, with
   `<SDD>/task-reviewer-prompt.md` filled in: the slice's plan task as the brief
   (`bash <SDD>/scripts/task-brief <plan> <N>` prints it), the spec's Global
   Constraints, the builder's report, BASE/HEAD and the package path. It returns
   two verdicts: matches the spec, and is well built.
4. **Fix round**: the builder fixes; then a fresh Sonnet with
   `<SDD>/re-review-prompt.md` checks only that each finding was fixed and the
   fix broke nothing (not a second full review). Repeat 4 until clean.
5. **End of build**: offer Guy one final whole-branch review on the most capable
   model with `superpowers:requesting-code-review`'s `code-reviewer.md` (see
   `<SDD>/references/final-review.md`). Don't start it unasked.

Rules:
- The reviewer reads the brief itself. It must NOT invoke the `/code-review`
  skill: that skill forks in the background and its result goes to the main
  session, so the worker goes idle and never reports (lost 6 h on 2026-11-27).
- Always pass `model` explicitly; an omitted model inherits the session's most
  expensive one.
- Read every verdict yourself before telling Guy (SKILL.md Rules).

## Never an adversarial review per slice

The adversarial-review skill is for the spec and plan rounds (SKILL.md Steps 2
and 4), and for one optional pass over the whole branch at the end, only when
Guy asks for it.

Mechanical backstop: the PreToolUse hook `~/.claude/helpers/adversarial-gate.cjs`
denies the `adversarial-review` skill and any Agent brief that asks for one
unless `~/.claude/adversarial-review.ok` exists and is under 6 hours old. Only
Guy creates it (`! touch ~/.claude/adversarial-review.ok` from his prompt). So
before Step 2 (and again before any later review round if more than 6 hours
passed) ask Guy to open the gate; never touch the file yourself, never reword a
brief to slip past the hook.

Why: on 2026-11-12 the organic-comments build ran a full adversarial review
after every one of 4 slices (8 passes, ~150 dispatches in the session) because
the skill's old trigger text said "use after each phase". Guy: "make sure it
won't happen again without my asking".
