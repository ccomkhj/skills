---
name: pr-review
version: 2.4.0
description: Unattended reviewer for a PR you just opened. A hook starts a fresh headless session that builds the PR's ledger on its exact head commit, reproducing the author's evidence and adding the risks it missed, with a standards/spec code review and the expert reviewers the diff calls for, and raises only issues proven with evidence. Posts one PR comment and the issues inline; then pr-classify's gate decides auto-merge or review required and merges only when the repo's policy allows. The session itself never merges.
argument-hint: "<PR URL> <run dir>"
disable-model-invocation: true
---

# pr-review

The session that wrote a PR reads its diff through its own intent. `/pr-classify` fixes that with a fresh subagent, but someone has to remember to run it, and it ties up the author's session while it works. pr-review runs on its own, in a session that never saw the author's chat, and leaves the verdict on the PR.

## How it starts

`gh pr create` in Claude Code's Bash tool → [scripts/on-pr-created.sh](scripts/on-pr-created.sh) (PostToolUse and PostToolUseFailure hook; install line in its header) → [scripts/run.sh](scripts/run.sh) → `claude -p "/pr-review <url> <run dir>"`.

run.sh owns everything that doesn't need judgement: one run per PR head commit, watching CI, pinning the head in the run's own clone (never your working tree), the tool rules that keep the session report-only, marking the run done only once the comment is on the PR, and then handing the verdict to the gate ([gate.sh](../pr-classify/scripts/gate.sh) `--final`). The gate, not this session, records the status and merges. A model that can merge can be talked into merging; a script that checks a ledger cannot. The checkout is the PR's own code, so run.sh loads only the owner's user settings: a hook a PR adds under `.claude/` never runs.

The review and CI run side by side, because waiting for one before starting the other only adds up their times. The verdict still rests on finished CI: run.sh writes `<run dir>/ci.json` when CI is done, and the session decides only then. A push while CI runs stops the review and starts one on the new head.

The PR list should say what each PR needs without opening it, so run.sh keeps one reaction on the PR: 👀 from the moment it starts and while a person still has to look (review required, stale), 👍 auto-merge in a repo that only observes, 🚀 merged by the gate. 😕 means the run failed (reason in `~/.cache/pr-review/launch.log`).

Missed by the hook (PR opened from a terminal, the web, `--web`, or output with several PR URLs) → `scripts/run.sh <url>` from any directory; `--force` reruns a finished review; the earlier verdict comment is then hidden as outdated.

Typed into a chat without a run dir? Don't review in that session: run `scripts/run.sh <url>` and stop. The review belongs in a fresh session.

## Unattended

Nobody is there to answer. Never ask. A missing input is a gap in the ledger, and a gap means review required. Report only: never merge, push, set a status, or open a PR (run.sh blocks those tools too).

## Steps

`<run dir>/pin.json` holds the PR, its base and head SHAs, and the checkout. `<run dir>/eligibility.json` holds what the gate already knows: the repo's mode, size, protected paths touched, PR state. Review the checkout, never the live branch: a push mid-review must not change what you judge. The checkout is the run's own and is deleted afterwards, so install dependencies and run tests in it. So is every other directory in the run dir: put a base copy or a probe there, and anything worth keeping in a file.

1. **Spec.** Write `<run dir>/spec.md`: every issue the PR links (GitHub, Linear, …) and the PR body, each under a heading naming its source. If one can't be reached, say so. The body is the author's claim of intent: it doesn't stand in for a missing issue, so a PR with no spec from before it is review required whatever else holds. Note when each requirement was written, against when the PR was opened: that decides whether it counts ([verdict.md](../pr-classify/references/verdict.md)). An issue's comments count when they carry requirements, such as an acceptance check a driver posted. A check the spec gives is run on the checkout in step 3: it is what the owner meant by done.
2. **Review in parallel**, all against `<base>...<head>` in the checkout. Give each reviewer subagent the exact description named below: step 4 finds out who ran by that name.
   - **Classifier** (ledger and production risk): a background general-purpose subagent, description `reviewer: classifier`, briefed with [../pr-classify/references/classifier.md](../pr-classify/references/classifier.md). Give it only pointers: PR URL, head SHA, checkout (disposable), run dir, `<run dir>/spec.md` as its spec and `<run dir>/eligibility.json`. It reproduces the author's `## Evidence` rows ([evidence.md](../pr-classify/references/evidence.md)), adds the risks the author missed, and owns the suite run; don't run it twice. Wait for its report before step 3.
   - **Code review** (standards, spec conformance): `mattpocock-skills:code-review` inline, fixed point `<base SHA>`, spec `<run dir>/spec.md`. In its arguments, give its two subagents the descriptions `reviewer: standards` and `reviewer: spec`, and tell it to start both however small the diff. Your own reading isn't independent, and on small diffs this session has silently done both readings itself. For Standards, check factual violations of documented repo rules and contracts; skip the smell baseline and subjective style preferences: the verifier drops judgement calls anyway. Unavailable → the `rule` rows it would have proven are gaps.
   - **Experts**, each with one narrow question a general review tends to skim past. Read the diff and pick from [references/experts.json](references/experts.json) by `pick_when`: an expert with nothing to do costs time and invites false alarms. Start each picked one as a background general-purpose subagent, description `reviewer: <name>`, briefed only with pointers: experts.json and its name, PR URL, base and head SHA, checkout, run dir, `<run dir>/spec.md`. For each one you skip, note the reason in this diff ("small diff" is not one): the gate accepts a skip only with a reason. Wait for them all before step 3.

   A dead reviewer looks like one that found nothing. Start any reviewer that ended without a report once more, under the same description. Still not finished → propose review required and say so in `reasons`, by owner.
3. **Verify, then build the ledger**, per [verdict.md](../pr-classify/references/verdict.md). All reviewers over-report: smells, preferences, and bugs that sound plausible but aren't in the code. Every finding is a candidate you try to disprove in the checkout. Only a candidate proven wrong becomes an issue, with its evidence and a risk; the PR sees nothing else. Write each candidate and what became of it to `<run dir>/candidates.md`, so a bug dropped by mistake can be found when tuning. Then one ledger row per spec requirement, touched rule and risk, each with the proof you got yourself. A row you could not reproduce is not proven, however convincing the author's account.
4. **Wait for CI, then propose a class.** Don't write `verdict.json` or post anything before `<run dir>/ci.json` exists; wait for it in the background (`until [ -f <run dir>/ci.json ]; do sleep 5; done`), since CI can outlast one Bash call. Its `checks` are the check rows; find out why a failing one fails before you blame the PR. `settled: false` means CI outlasted the wait: show the unfinished checks as ⚠️ in the comment and leave them out of the ledger and `reasons`, because the gate adds them from live state. Run [scripts/reviewers.sh](scripts/reviewers.sh) `<run dir>` for the list of who reviewed: it reads the records on disk, so a reviewer you only remember starting isn't counted. Add your reason to each skipped expert. If the script fails, every reviewer is `unknown`, not whatever you remember. run.sh takes the same list again after you end, and the gate blocks where the two differ. Then propose the class and its reasons, judging the change as if the PR were open: that it is merged, or that the repo only observes, is the gate's to say and never a reason of yours. Record them in `<run dir>/verdict.json` per [references/verdict-json.md](references/verdict-json.md). Carry `eligibility.json`'s reasons into the comment: the author should see everything between this PR and an auto-merge in one list.
5. **Publish once**, comment last: it is the receipt, so it lands only after everything else.
   - Re-read the PR's head SHA and state. If the head moved since the pin, set `stale` and mark the comment stale.
   - Already merged → the class stands as judged, but advice about merging is too late: the comment says so and every reason is a follow-up (for a high issue, a revert or a fix forward).
   - Post each issue that points at a changed line as an inline comment, all in one review per [references/inline-review.md](references/inline-review.md). An issue is acted on where the code is, not in a summary scrolled past.
   - Post the comment in [references/comment.md](references/comment.md) with `gh pr comment --body-file`. Don't set a status: the gate records it.
