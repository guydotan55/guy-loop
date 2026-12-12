# guy-loop: build reviews

Read this when the builder starts landing commits (Step 5).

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
   **Fill the template verbatim**: replace its `[PLACEHOLDERS]` and pass the
   whole prompt block unchanged, with the brief from `task-brief` and the
   package from `review-package`. Never summarize or rewrite it: a paraphrase
   drops rules the reviewer needs (warnings in test output are findings, the
   structure checks, the missing-evidence rule) and misses real bugs.
4. **Fix round**: the builder fixes all findings in one round; then a fresh
   Sonnet with `<SDD>/re-review-prompt.md` (filled verbatim, same rule) checks
   only that each finding was fixed and the fix broke nothing. A second fix round needs the user
   (attended) or ends the run `stopped:second-fix-round` (runner). After an
   Opus takeover, the fix round follows rule 9 of
   [opus-fallback.md](opus-fallback.md). Plugs set: fix + re-review repeat
   until clean, with no cap and no question
   ([autonomous.md](autonomous.md) section 12).
5. **End of build**: the final review below. Start it yourself when the run is
   autonomous or unattended (nobody to answer), or when Guy said to run the loop
   all the way ("all the way", "to the end", "autonomous", "don't wait for me").
   Otherwise offer it; don't start it unasked.

Rules:
- The reviewer reads the brief itself. It must NOT invoke the `/code-review`
  skill: that skill forks in the background and its result goes to the main
  session, so the worker goes idle and never reports (lost 6 h on 2026-11-27).
- Always pass `model` explicitly; an omitted model inherits the session's most
  expensive one.
- Read every verdict yourself before telling Guy (SKILL.md Rules).

## Final review (Guy, 2026-12-07)

One review of the whole branch once every slice is built. It starts by itself
in an autonomous or unattended run, or when Guy said to run the loop all the way
("all the way", "to the end", "autonomous", "don't wait for me"). In every other
case, offer it and start only after Guy says yes. Each slice reviewer saw one slice; this checks how they fit together. Its
size follows the mode Guy picked at the start.
Plugs set ([autonomous.md](autonomous.md) section 12): the mode picked at the
start (by the user or the consultant) sets the size; full adds
adversarial-review without asking when the branch is risky; the fix round and
its re-review repeat until no Blocker or Major remains, and leftover Minors go
to the top of the PR.

`MERGE_BASE` = `git merge-base <base-branch> HEAD`. Build the package with
`bash <SDD>/scripts/review-package <plan> <MERGE_BASE> <HEAD>`.

### Skinny: one fresh Sonnet

- **One slice only?** Skip the final review: that slice's review already read
  the whole branch. Say so in the report instead of offering it.
- **Otherwise** (start or offer, as above) ONE fresh Sonnet worker with
  `superpowers:requesting-code-review`'s `code-reviewer.md`, given the spec, the
  plan and the package path. It checks bugs and "matches the spec" in one pass,
  which is enough for a small build.
- Not `/code-review`: a worker that runs it never reports (Rules above). No
  adversarial: skinny's risk check already offers a switch to full for risky
  work.
- Findings then follow full steps 3-5 below.

### Full: two lenses together

1. **Risky?** If the branch touches logins or permissions, sending messages,
   deleting data, the database structure, or secrets, ask Guy whether to add
   adversarial-review. Yes: it joins step 2. No: skip it. In an "all the way"
   run, ask while the other two lenses are already running; don't hold them for
   the answer. With nobody to answer (unattended), skip it and say so in the
   report.
2. **Run together** (start the two always-on lenses right away), over `MERGE_BASE..HEAD`, all from the same package:
   - **Code matches spec?** A fresh Opus worker with
     `superpowers:requesting-code-review`'s `code-reviewer.md`, given the spec,
     the plan and the package path.
   - **Bugs?** The main session runs `/code-review high <branch>` itself, from
     the build worktree. Never hand it to a worker (Rules above).
   - **Adversarial**, only if Guy said yes in step 1: a fresh Opus worker running
     adversarial-review on the same package.
3. **One list**: the main session merges the findings, checks each one, and
   drops the false ones.
4. **One fix round**: ONE fixer gets the whole list (not one per finding); then
   a fresh Sonnet with `<SDD>/re-review-prompt.md` checks only those fixes. No
   second fix round (`<SDD>/references/final-review.md`).
5. **Leftovers** that still matter go to Guy to decide.

`/code-review ultra` (cloud, billed) is Guy's own call; never start it.

## Never an adversarial review per slice

The adversarial-review skill is for the spec and plan rounds (SKILL.md Steps 2
and 4), and for the final review (above): when the branch is risky and Guy
says yes, or when he asks for it.

Why: on 2026-11-12 the organic-comments build ran a full adversarial review
after every one of 4 slices (8 passes, ~150 dispatches in the session) because
the skill's old trigger text said "use after each phase". Guy: "make sure it
won't happen again without my asking".
