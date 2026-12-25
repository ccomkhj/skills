---
name: pr-review
version: 2.4.0
description: Unattended reviewer for a PR you just opened. Posts one PR comment and the issues inline; then pr-classify's gate decides auto-merge or review required.
argument-hint: "<PR URL> <run dir>"
disable-model-invocation: true
---

# pr-review

With only a URL, launch `scripts/run.sh <url>` and stop. A fresh session reviews the PR independently of the author's chat. Use `--force` only for an intentional rerun.

With a run dir, work unattended and report only. Never merge, push, set status or open a PR. Missing proof means review required. Use `pin.json` for the checkout and `base...head` throughout. Run tests there. Only files at the run dir root survive cleanup.

## Establish intent

Collect the PR body and linked issues (including requirements in comments) in `spec.md`, with sources, dates and access gaps. Only requirements predating the PR establish independent intent. Run any specified acceptance checks.

## Get independent readings

Start these in parallel, even for small diffs. The exact descriptions let [reviewers.sh](scripts/reviewers.sh) verify participation.

- Give a background general-purpose `reviewer: classifier` the [classifier brief](../pr-classify/references/classifier.md), PR URL, pin, run dir, spec and `eligibility.json`. It owns the suite run.
- Run `mattpocock-skills:code-review` inline with the pinned base and spec. Require both `reviewer: standards` (documented rules and contracts only) and `reviewer: spec`. Missing coverage leaves gaps.
- Select [experts](references/experts.json) by diff and `pick_when`. Give each background general-purpose `reviewer: <name>` its entry, PR URL, pin, run dir and spec. Justify each skip from the diff.

Wait for all reports. Retry a missing report once under the same name, then require owner review if still missing.

## Verify and publish

Try to disprove each finding in the checkout. Record every disposition in `candidates.md` and publish only verified issues. Build the [ledger](../pr-classify/references/verdict.md) from reproduced evidence. Use `scripts/reviewers.sh <run dir>` plus skip reasons for participation (all unknown on failure).

Judge as if open, regardless of repo mode. Recheck head and state before writing [verdict.json](references/verdict-json.md). Mark a moved head stale in both verdict and comment. For merged PRs, present blockers as follow-ups.

Post changed-line issues in [one inline review](references/inline-review.md), then the [summary](references/comment.md) with eligibility reasons via `gh pr comment --body-file`. Post it last because it signals completion to the gate.
