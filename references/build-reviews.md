# guy-loop: build reviews

Read this when Codex starts landing commits (Step 5) and before Step 2 (review gate).

## Rule (2026-11-12, Guy)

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
  the spec and plan rounds (SKILL.md Steps 2 and 4), and for one optional pass over the whole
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

