# Changelog

## 0.5.3 - <merge date>

- Autonomous mode: an ask-human answer from the run's own `wait-until` or `lookup` counts like a chat reply, the mode question included; the session no longer holds it for a chat re-confirm. Irreversible steps keep their own yes.

## 0.5.2 - <merge date>

- Attended plug runs use the AskUserQuestion dialog again, with the ask-human phone copy sent first; first answer wins. Only Autonomous runs (ledger `mode` = `autonomous`) ask in plain chat text, and the ask-guy hook denies the dialog only then.

## 0.5.1 - <merge date>

- Autonomous mode: every chat text the user reads is short and plain (at most 5 lines, `- ` bullets, no shas, file:line refs, ids or inside words). The 🔵 PR notify carries the link and at most 4 bullets; the CLI adds "waiting for your merge"; consultant sources never go in the chat.

## 0.5.0 - <merge date>

- Autonomous mode, a third mode offered only when private plugs are set (`~/.claude/guy-loop.local.md`: a consultant skill, an ask-human CLI, a private terms file). Every question goes to the chat and through the ask-human CLI at once; 30 minutes of silence turns the run Autonomous; the consultant answers with a label and reason, your-call questions get a 1-hour clock; reviews on Opus, the build on Codex gpt-6.1-sol high with more Opus takeovers (logged out, launch failure, mid-build failure); per-slice and final-review fix rounds repeat until clean; it never stops mid-run and never merges. New `references/autonomous.md` and `scripts/ledger.py`.
- New `scripts/privacy-scan.py`: before a push to a public repo it scans the branch for private terms (a private terms file plus the consultant's sources) and private-looking shapes, and `fix` redacts the terms and squashes onto the branch's merge base, never with a force push. It also checks PR text.
- New `scripts/decisions-block.py`: the Decisions block at the top of the PR (who answered what, steps not done, outages, items to check), with sources and session ids only on a private repo.
- Per-slice reviews fill the SDD reviewer templates verbatim (`references/build-reviews.md`): a paraphrased brief drops rules and misses real bugs.
- No plugs, or an unattended runner session (`SAT_RUNNER_RUN_ID` set): unchanged.
- New red flags for plug runs.

## 0.4.1 - 2026-12-09

- The final whole-branch review starts by itself when the run is autonomous or unattended, or when Guy said to run the loop all the way ("all the way", "to the end", "autonomous", "don't wait for me"). Every other run still offers it and waits for a yes. On a risky branch in an "all the way" run, the adversarial-review question is asked while the other two lenses already run; with nobody to answer, adversarial is skipped and the report says so.

## 0.4.0 - 2026-12-08

- Codex → Opus fallback in Step 5 (new `references/opus-fallback.md`). When Codex reaches 90% of its 5-hour or weekly usage limit, or hits the limit, an Opus builder finishes the slice Codex was on: Codex stops after its next commit (max 20 min), `codex-handover.sh` saves its unfinished work, and one fresh Opus agent builds each remaining task. Every later slice checks usage again and goes back to Codex when it is under 90% or unknown. Only a logged-out Codex still stops the loop. Needs codex-use with `--usage-stop`, `codex-handover.sh` and usage in preflight.
- Per-slice build reviews get one fix round. A second one needs the user (attended) or ends the run `stopped:second-fix-round` (runner).

## 0.3.3 - 2026-12-08

- The adversarial-review gate is gone: no file to open before a review round. A risky branch's final review now asks Guy directly whether to add adversarial-review.

## 0.3.2 - 2026-12-07

- Final review (offered at the end of the build, run only on a yes) now has two lenses run together: a fresh Opus with `requesting-code-review`'s `code-reviewer.md` (does the code match the spec?) and `/code-review high` run by the main session (bugs). A risky branch (logins, sending, data deletion, DB structure, secrets) adds adversarial-review once Guy opens the gate. The main session merges and checks the findings, then one fixer and one scoped Sonnet re-review. `/code-review ultra` stays the user's call. Skinny gets a light version: one fresh Sonnet with `code-reviewer.md` (bugs + spec in one pass), skipped when the build was a single slice.

## 0.3.1 - 2026-12-02

- Per-slice build reviews now use `superpowers:subagent-driven-development`'s reviewer brief (`task-reviewer-prompt.md`) on a fresh Sonnet, with `review-package` for the diff and `re-review-prompt.md` for fix rounds. Replaces the per-slice `/code-review`. The end-of-build offer is one whole-branch review with `requesting-code-review`'s `code-reviewer.md`.

## 0.3.0 - 2026-11-29

- The mode question now comes first, before the spec is written.
- No draft approval in either mode; the questions replace it.
- Full: the spec is written with brainstorm + "grill me" questions (AskUserQuestion), and spec reviews repeat until a round finds no Blocker or Major, with no round limit. User answers (Hard Questions, Majors left unfixed) become locked decisions for every later reviewer. The plan review stays at 1 round.
- Skinny: a few quick AskUserQuestions replace brainstorming; the single spec review is now a fresh Opus agent (was Sonnet); a risk-check switch to full goes straight to the full spec reviews and runs to the end.
- With nobody around to answer, the loop stops and reports (was: default to full).
- SKILL.md slimmed (progressive disclosure): reviewer brief, build reviews and red flags moved to `references/`.

## 0.2.0 - 2026-11-29

- New skinny mode, asked at the start of every run: 1 fresh-Sonnet spec review, one fix round, the plan (no plan review), then Codex via codex-use.
- Full mode is the existing loop, unchanged.
- Skinny warns and offers full if the spec turns out risky; an unattended run with nobody to ask defaults to full.

## 0.1.0 - 2026-10-29

Initial public release.

- Spec-to-build loop: brainstorm a spec, up to 2 fresh-Opus adversarial reviews, a reviewed plan (1 more fresh-Opus review), then a Codex build via codex-use.
- Hard cap of 3 review dispatches; every reviewer is a new agent.
