---
name: pr-classify
version: 1.6.0
description: After /pr, independently assess whether to merge, request targeted human review, wait for checks, or fix a blocker. Record the GitHub verdict and ask before merging.
argument-hint: "[PR number or URL]"
disable-model-invocation: true
---

# pr-classify

Lead with the next action from [references/verdict.md](references/verdict.md). Only **Merge** permits a merge offer.

A fresh reviewer avoids inheriting the author's assumptions. Start a new subagent without conversation history. Give it only the target, base, pinned head SHA, repo path and [classifier brief](references/classifier.md).

## Steps

1. **Pin the target and its head SHA.** Argument, else the current branch's PR. No PR yet → the subagent classifies the branch against its base, and the merge offer includes opening the PR with the `/pr` body. The SHA is what gets judged, so it is also what the verdict is recorded on.
2. **Dispatch** the fresh subagent and wait for its report.
3. **Relay the verdict as returned.** You may escalate it if you know something it couldn't (e.g. a known prod incident in that area); never downgrade it, since your read is the biased one. pr-review may already have judged this head with a spec and a second lens. Every open reason in its latest comment for this SHA (an issue, an assumption marked ⚠️ or ❌, a decision left to a person) carries into the gates until evidence or that person's decision clears it. The classifier's silence clears nothing: send it the reason for a targeted check.
4. **Record the verdict** you relayed as a commit status on the pinned SHA, per [references/verdict-status.md](references/verdict-status.md).
5. **Check the head again before acting.** If it changed, reclassify. Otherwise follow the recommendation.

## Merge with approval

- Ask once, naming exactly what will happen: "Merge #N into dev, then promote dev → main?" with options both / dev only / don't merge.
- **dev → main flow**: detect it from repo docs, CI that gates `main` on a `dev` head, or the PR targeting `dev`. The promotion carries every commit on dev, not just this PR, so check `main..dev` first: anything else riding along is unclassified; send it through the same fresh classifier or list it in the question. Reuse an open dev → main PR if one exists. Match the repo's past promotion merge method (usually a merge commit; squashing dev → main diverges the branches and conflicts the next promotion). Keep dev alive: no `--delete-branch` on the promotion.
- Require the reviewed head SHA when merging through the normal path with the repo's merge method. If branch protection blocks it, report and stop; an admin override defeats the review the protection exists for.
