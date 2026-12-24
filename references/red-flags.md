# guy-loop: red flags

Read this first, before Step 0's mode question. If you catch yourself thinking a left-column thought, do the right column.

| Thought | Reality |
|---|---|
| "This change is small, I'll just run skinny" | Ask. The user picks the mode every time unless they named it. |
| "I'll write the spec first, then ask the mode" | The mode comes first; it decides how the spec is written. |
| "Nobody's answering, I'll pick full and carry on" | Stop and report. Never pick the mode or answer questions for the user. |
| "The request is clear, brainstorming says just do it" | Not inside guy-loop full. Always ask the brainstorm + grill questions. |
| "I'll show the spec and wait for an OK" | Neither mode has a draft approval. The questions replace it. |
| "Next round is the same reviewer, I'll just SendMessage it" | Fresh agent every round. The skill's rule. |
| "Round 6 and still Majors, I'll stop and go to the plan" | Full runs until a round is clean. Fix, ask the user about Majors you won't fix, run the next round. |
| "The reviewer re-raised something the user already decided" | Hand every user answer to the next reviewer as a locked decision. |
| "Only Minors left, but one more round to be safe" | Minors only = clean. Fold them in and go to the plan. |
| "Plan review found Majors, one more plan round" | Plan review is 1 round. Fix; Majors you won't fix and disputes go to the user. |
| "Plan is simple, skip its review" | In the full loop the plan review is mandatory. Only skinny skips it, and only because the user picked skinny. |
| "Skinny review was NOT READY, one more round" | Skinny is 1 review + 1 fix round. More only on the user's explicit ask. |
| "The skinny spec is risky, I'll switch to full" | Say why in one line and ask. The user switches, never you. |
| "Codex is at 90% / hit its limit, I'll stop and ask" | No: hand over to Opus per Step 5. Only a logged-out Codex stops. |
| "I'll self-review the plan, I wrote it" | Author review never counts. Full: dispatch the plan review. Skinny: no plan review at all, and no self-review in its place. |
| "Brainstorming says invoke writing-plans now" | Not inside guy-loop. Spec reviews come first. |
| "Plugs are set, I'll skip the phone copy and just use AskUserQuestion" | No: attended = the ask-human CLI first, then the dialog; first answer wins ([autonomous.md](autonomous.md) section 5). |
| "The run is autonomous, I'll open AskUserQuestion anyway" | No: autonomous = the chat text and the ask-human CLI only; the hook denies the dialog. |
| "Guy is silent, I'll stop and wait" | No: with plugs, after 30 minutes of silence the run turns Autonomous (autonomous.md section 6). Without plugs, Step 0's "Nobody to answer" rule holds. |
| "I'll edit the ledger JSON by hand" | No: every ledger change goes through `scripts/ledger.py`. |
| "A builder may send it, it's just one message" | No: builders never send anything; it's a NEEDS-APPROVAL step (autonomous.md section 9). |
| "The consultant said so, I'll write it as Guy's decision" | No: write the consultant's label and reason, `<label> — <reason>`. Only the user's own answers are the user's decisions. |
| "Autonomous run, I'll merge the PR" | No: guy-loop never merges; the run ends with a PR and the user merges it. |
