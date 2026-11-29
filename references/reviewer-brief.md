# guy-loop: reviewer brief

Read this before every review dispatch (Step 2 and Step 4). Fill every field.

```
GOAL: Adversarial review of <spec|plan> at <absolute path>. Round <n> of guy-loop (<full|skinny>).
CONTRACT: Read ~/.claude/skills/adversarial-review/SKILL.md and follow it
  exactly. You are the dispatched reviewer: do not dispatch further reviewers.
  Do not recommend or launch a panel.
SEAT MODEL: dispatched on opus, user chose it via the guy-loop mode question;
  main session is <session model>.
ARTIFACT: <path(s)>. Read the files themselves, not a summary.
  (Plan review: also <spec path>; check the plan covers the spec.)
LOCKED DECISIONS (verbatim Q+A, each with a one-line mapping to the artifact;
  do not re-litigate): every answer from Step 1's questions, plus every user
  answer since (Hard Questions, Majors the user chose to leave).
OUT OF SCOPE: ...
ALREADY VERIFIED (bare evidence; re-verify, don't re-flag): ...
PRIOR ROUNDS (round 2+ only): findings from ALL prior rounds, fixes with
  locations, deferrals, disputes.
DON'T: edit any file. Don't consult an advisor model. If a command fails twice
  with the same error, stop and report.
REPORT: the full adversarial-review output (Findings, Hard Questions, Seeds
  checked, Carried forward, Verdict, Seat model). Hand it back to the main
  session through your harness's report channel (SubagentHandback if you have
  it, otherwise SendMessage; never both). The task is not done until it's sent.
```

Never put your reasons for why the artifact is good in the brief. Evidence only.
