---
name: pr-classify
version: 2.2.0
description: Decide whether a PR can merge unattended. Two classes, auto-merge or review required, from a ledger of proven requirements, rules and risks plus deterministic gates (repo policy, protected paths, size, checks). Reuses pr-review's ledger for the same head instead of re-running it. Merges only through gate.sh, pinned to the judged head; otherwise names who must clear each reason.
argument-hint: "[PR number or URL]"
disable-model-invocation: true
---

# pr-classify

Lead with the class from [references/verdict.md](references/verdict.md). Auto-merge is strict by design: it is the only class under which a PR merges without a person, so it needs every claim proven, not just no objection raised.

Judgement and decision are split. A reviewer builds the **ledger** (what must hold, the proof it got, what breaks). [scripts/gate.sh](scripts/gate.sh) decides from the ledger plus facts no model should judge, and it is the only thing that merges. The gate can lower a class, never raise it, so a persuasive PR body or a lenient reviewer cannot buy a merge.

## Steps

1. **Pin the PR and its head SHA.** Argument, else the current branch's PR. The SHA is what gets judged, recorded and merged. No PR yet → classify the branch, but only a PR can be auto-merged: offer to open one with the `/pr` body.
2. **Reuse what pr-review proved.** It runs on every new PR head and leaves `~/.cache/pr-review/<host>_<owner>_<repo>_<N>_<head12>/verdict.json`. A verdict for this exact head is the ledger: don't redo it. Missing or for another head → start `pr-review/scripts/run.sh <url>` (a fresh headless session) and wait for it. In a repo where it can't run, dispatch a fresh subagent with no conversation history and the [classifier brief](references/classifier.md), then write its report as `verdict.json` in a run dir of your own ([format](../pr-review/references/verdict-json.md)), with `reviewers` listing the classifier as finished: the gate won't merge what nobody independent reviewed. Your own session wrote or discussed this code, so its read is the biased one.
3. **Add only what you know and the ledger couldn't.** A known incident in that area, an owner decision already on record. You may lower the class with a reason, never raise it: a row the reviewer left `author` or `gap` stays that way until something reproduces it.
4. **Run `scripts/gate.sh <PR URL> <head SHA> <run dir> --final`.** The PR and head are arguments, never read from the run dir, which a review session can write. It checks the ledger against the bar, reads the repo's [policy](references/policy.md) from the PR's live base branch, records the [status](references/verdict-status.md), and merges an auto-merge PR when the policy's mode is `merge`.
5. **Report the class and every reason**, grouped by who can clear it:
   - `author` reasons can be cleared by a commit: a fix, a test, a reproduction. Offer to make it, then the new head goes through pr-review and the gate again.
   - `owner` reasons need the person in front of you: a decision, a protected path, size. Ask for exactly that decision.

## Merging after review

When the class is review required and the owner has decided, merging is theirs, not the gate's. It is a reviewed merge, not an auto-merge.

- Ask once, naming exactly what will happen: "Merge #N into dev, then promote dev → main?" with options both / dev only / don't merge.
- Merge with the head pinned (`gh api -X PUT repos/{o}/{r}/pulls/{n}/merge -f sha=<head>`) and the repo's merge method. If branch protection refuses, report and stop: an admin override defeats the review the protection exists for.
- **dev → main**: detect it from repo docs, CI that gates `main` on a `dev` head, or the PR targeting `dev`. The promotion carries every commit on dev, so check `main..dev` first: anything else riding along is unclassified, so classify it or list it in the question. Reuse an open dev → main PR. Match the repo's past promotion method (usually a merge commit; squashing diverges the branches). No `--delete-branch` on the promotion. The gate never promotes.
