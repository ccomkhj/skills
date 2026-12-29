---
name: improve-skills
version: 1.2.1
description: Fold one lesson into one existing skill, behind a confirmation gate, then rerun old and new on the same tasks and let a blind judge say whether the edit helped.
argument-hint: "[skill | lesson | handoff-file F<n>]"
disable-model-invocation: true
---

# improve-skills

A skill should absorb what you learn while using it. Mid-session you hit friction, get corrected, or find a better way — each is a **lesson** the skill should have known and didn't. This turns one lesson into one skill edit, behind a **gate**: nothing is written until you approve the proposal.

One skill per run. The single highest-value change, made well and confirmed, beats a batch of half-considered edits — and it keeps the confirmation honest. Targets are skills whose source you keep in git, called `<repo>` below: resolve links, and never edit a plugin's cached copy, because the next update overwrites it. This skill *edits* existing skills, it does not create new ones.

## Step 1 — Collect lessons

Gather candidate improvements from two sources:

- **Session** — scan what happened this session for the moments a skill fell short: a correction you gave, friction the agent pushed through, a workaround it discovered, a mistake a skill should have prevented. Each is a candidate lesson.
- **Direct** — if the invocation named a skill, a specific change, or a handoff file and finding (`<file> F3`, written by skill-flow or scan-sessions-and-learn), that is the lesson; take it as given (still confirm the target in Step 2).

For each lesson capture three things: (a) what was learned, (b) which repo skill it belongs in, (c) why that skill is currently silent or wrong about it. A lesson with no home skill is out of scope — note it as "no target, maybe a new skill" and set it aside.

**Completion:** a list of candidate lessons, each tied to exactly one existing skill in the repo with a one-line rationale — or an explicit "no actionable lesson found" when the session surfaced none.

## Step 2 — Choose the one skill

If the lessons cluster on a single skill, that is the target. If they span several, present the shortlist (skill · the lesson · why it matters) and ask the user to pick one, recommending the highest-value. Then read the whole target `SKILL.md`, plus any reference file the change would touch, so the edit fits its structure and voice.

**Completion:** exactly one target skill chosen and its `SKILL.md` (and any affected reference file) fully read.

## Step 3 — Draft the proposal

Load the `writing-for-agents` skill (from mattpocock-skills) if it is installed, then design the concrete edit. In particular:

- **A check before prose** — if a script or a test can catch the mistake, propose that; an agent can skip a sentence.
- **Place it right on the information hierarchy** — inline step/reference vs. a disclosed file — so the top doesn't bloat.
- **Single source of truth** — change the meaning in one place; if it shifts what the skill triggers on, update the description too.
- **No duplication, no no-ops** — prefer strengthening or introducing a leading word over restating something the skill already says or the model already does.
- **Minimal and in-voice** — the smallest change that lands the lesson, in the skill's existing tone. Don't pad the skill: every added line costs attention on every run, so prefer rewording or replacing existing lines, and add new content only when the lesson can't land otherwise.

**Completion:** a written proposal a reader could approve or amend *without seeing the file* — naming the target skill, the exact change (before→after or added/removed lines) and where it goes, and the lesson driving it.

## Step 4 — The gate

Show the proposal. Ask the user to approve, amend, or reject. Fold feedback back into the Step 3 proposal and re-present until they approve. **Write nothing before approval.** On outright rejection, stop and report.

**Completion:** explicit user approval of a specific proposal, or a clean stop on rejection.

## Step 5 — Apply

Make exactly the approved edit — no scope creep to other files or to other improvements you happen to notice. Bump the skill's version if it carries one and the change is substantive.

**Completion:** the approved change is written to the one target skill; nothing else is modified.

## Step 6 — Compare old and new

An edit that reads well can still make the skill worse, and rereading it won't show that. Run [scripts/pairwise.py](scripts/pairwise.py) on the skill: both versions redo the same tasks and a blind judge picks the better result (`--help` has the case format, the limits and the verdict rule).

Cases live in `<repo>/.inspect/evals/<skill>/`; keep `.inspect/` gitignored, because transcripts are private. Reuse what is there. Cut new ones from real sessions with [scripts/trim_session.py](scripts/trim_session.py), which redacts what the judge's vendor must not see. Include a session the lesson didn't come from and one where the skill worked, because an edit can win at home and do harm elsewhere. Write each expected outcome before the first run, and never change a case to rescue a verdict.

- **BETTER** — keep it.
- **NOT PROVEN** — keep only what a command proves (a crash, a dead path), what shortens the skill, or what the user asked for knowing this. Revert the rest.
- **WORSE** — revert.

Read the pairs the new version lost before acting: the judge can be wrong about a fact you can check. After a revert, try at most one narrower edit. More tries on the same cases only fit the cases. If no task can run in the sandbox, call the edit untested.

**Completion:** a verdict from the script, or "untested" with the reason, and the skill left in the state it calls for.

## Step 7 — Verify & report

Re-read the edited region: confirm it reads cleanly, added no duplication or sprawl, and left the skill internally consistent — description matches body, links resolve. Report the verdict with its table first, then which skill changed, what changed or was reverted, the lesson behind it, and any leftover lessons parked for a future run.

**Completion:** edited region verified consistent; report delivered, listing the change and any deferred lessons.
