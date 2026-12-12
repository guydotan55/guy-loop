# guy-loop: Opus fallback (Step 5)

Read this before the first Codex launch in Step 5. Rules 1-3 apply to every
launch. The rest apply once Codex reaches 90% of a usage limit or hits it.

Words used below:
- **Slice**: one Codex launch's worth of plan tasks, as the plan groups them.
- **Attended**: the user is in the session. **Runner**: an unattended session
  drives the loop; it ends the run with a stop reason instead of asking.
- `$S`: codex-use's scripts folder (codex-use SKILL.md). In a Monitor command,
  write the literal path. `<dir>` is the build worktree; `<run>` and
  `<attempt>` are codex-use's run and attempt folders.

Opus finishes only the slice it took over. Every later slice starts again at
rule 2, so it goes back to Codex when usage allows.

## Before every launch

1. **Clean tree.** Before any launch or `--resume`,
   `git -C <dir> status --porcelain` is empty. Snapshot `status --porcelain`
   before running verify commands; afterwards delete only paths that are new
   since the snapshot and untracked. Commit only intended files (the spec, the
   plan). Anything else dirty → stop (attended: tell the user; runner:
   `stopped:dirty-tree`).
2. **Usage check, every slice.** Read `usage` from preflight (codex-use Step 1)
   before **every slice's** launch and before every `--resume`. Either known
   percent (5-hour or weekly) ≥ 90 → don't launch or resume; Opus builds that
   slice from its start (rules 7-10). Both below 90, or `unknown` → Codex. An
   unknown reading can still end in `limit-hit`; that path to Opus is accepted.
3. **Watch with the stop.** Watch every launch and every `--resume` with
   `$S/codex-status.sh --terminal '<attempt>' --usage-stop 90` instead of
   codex-use Step 6's plain `--terminal` Monitor. Outcome `usage-high` or
   `limit-hit` → rule 4. Any other outcome → codex-use Step 7 as usual.

## When Codex reaches the limit

4. **Stop at a clean point.** On `usage-high` (first build or a Codex fix
   round), arm a Monitor that ends on Codex's next commit or a terminal state,
   max 20 min:
   ```
   command: start=$(git -C <dir> rev-parse HEAD); end=$((SECONDS+1200)); until [ "$(git -C <dir> rev-parse HEAD)" != "$start" ] || $S/codex-status.sh --terminal '<attempt>'; do [ $SECONDS -ge $end ] && { echo "NO COMMIT IN 20 MIN"; break; }; sleep 15; done
   ```
   Then `$S/codex-stop.sh <attempt>`. If the run ended on `turn.completed`
   during the wait, finish normally with codex-use Step 7: no handover. On
   `limit-hit`, stop at once (`codex-stop.sh` is a no-op on a run that already
   exited) and hand over.
5. **The rest of that slice stays on Opus.** After a handover, the rest of
   **that slice** (its remaining tasks and its fix round) stays on Opus, even
   if a Codex window resets. The next slice starts again at rule 2: back to
   Codex when known usage is < 90% (or unknown), else Opus from its start.

## Handover

6. **Finish, audit, hand over.** After the stop:
   `$S/codex-status.sh --finish <attempt>`, then
   `$S/codex-status.sh --audit <run>` (runner: `--audit <run> --refs heads,tags`).
   A BREACH is reported as on a normal finish (runner: in the PR body, outcome
   `pr-open`). Then
   `$S/codex-handover.sh <attempt> --plan <plan> --tasks <this slice's IDs, comma-separated>`,
   never the git commands by hand. It saves Codex's unfinished work to
   `<run>/codex-wip.patch`, resets the worktree and prints `UNTRAILERED <ID>`,
   `OPEN_FINDING <n>` and `HANDOVER OK …`. A refusal (exit 1), a plan or
   trailer error (exit 3) or a tree that is not clean afterwards → attended:
   tell the user and stop; runner: `stopped:handover`.
7. **What is left.** Build the remaining list from the plan itself (`### Task
   <ID>` headings, the same rule as `task-brief`), limited to **the current
   slice's task IDs**. The script's `UNTRAILERED`/`OPEN_FINDING` lines are a
   cross-check; a mismatch stops as in rule 6. Later slices are not the
   fallback's work: they follow rule 2.
   - First build: the slice's plan tasks with no `Plan-Task: <ID>` trailer.
     Check each against the diff before treating an untrailered task as done.
   - Fix round (handed over, or usage ≥ 90 before its `--resume`): the
     untrailered tasks (NEEDS-APPROVAL ones stay reported) plus the findings
     with no `Plan-Task: fix-<n>` commit, checked the same way.
   - Opus from a slice's start (rule 2): all of its tasks. No handover script
     runs; rule 1 already left the tree clean.
   - The builder of the half-finished task gets `<run>/codex-wip.patch` as a
     reference.

## Opus builds

8. **Builders.** One fresh `Agent(model: "opus")` per remaining task or fix
   batch. One commit each, with every trailer in the message's final block:
   `git commit -m '<subject>' --trailer 'Plan-Task: <ID>'` (fix batch: one
   commit per finding, `--trailer 'Plan-Task: fix-<n>'`). The brief carries the
   task text from `task-brief`, the plan's Global Constraints, the DON'T line
   from codex-use's brief template verbatim, this trailer rule, and the report
   headings (Done, Not done, Assumptions, How to verify). The per-slice Sonnet
   review ([build-reviews.md](build-reviews.md)) runs when the slice's last task
   lands. A `NEEDS-APPROVAL: <step>` goes to the user (attended) or the PR body
   (runner).
9. **One fix round.** After a handover, every review finding for the slice
   (Codex-built and Opus-built tasks) that no fix round has handled yet goes
   into ONE Opus fix batch after the slice's last task. That batch and its
   re-reviews are the slice's single automatic fix round (codex-use Step 8). A
   Codex fix round handed over mid-way is the same round: keep its finding
   numbers, number new findings from max+1, and list every number with its
   finding in the brief. Plugs set: the fix rounds repeat until clean instead
   (autonomous.md section 12).
10. **Verify.** After the slice's last Opus task, run the project's verify or
    test command and report it as codex-use Step 7 item 4 does (after a
    handover there is no `last-message.md`).
11. **Tell the user.** Claude usage is not checked. The chat gets one line:
    `Codex at N% (5-hour|weekly), Opus took over from task K`.
12. **Logged out is not a usage problem.** A logged-out Codex is unchanged:
    stop and tell the user. No Opus builder. Plugs set: autonomous.md
    section 8 replaces this rule.
