---
name: pr-review
version: 2.6.0
description: Unattended reviewer for a PR you just opened. Posts one PR comment and the issues inline; then pr-classify's gate decides auto-merge or review required.
argument-hint: "<PR URL> <run dir>"
disable-model-invocation: true
---

# pr-review

The author's session is biased, so a fresh one reviews, and a script decides the merge.

**Only a URL:** launch `scripts/run.sh <url>` in the background and stop; it starts that fresh session.

**A run dir too:** you are that session and its classifier, unattended and report-only, judging `base...head` from `pin.json`.

1. **Intent:** save the PR body and linked issues, with sources and dates, to `spec.md`.
2. **Reviewers:** decide which [experts](references/experts.json) this diff needs and start them in parallel as background subagents described exactly `reviewer: <name>`.
3. **Ledger:** meanwhile, follow the [classifier brief](../pr-classify/references/classifier.md) yourself, the test suite included.
4. **Verify:** once every reviewer has reported (retry a missing one once), try to disprove each finding and log the outcome in `candidates.md`.
5. **Verdict:** recheck the PR's head, then write [verdict.json](references/verdict-json.md) with only what survived.
6. **Publish:** post the [inline issues](references/inline-review.md), then the [summary comment](references/comment.md) last, because it tells `run.sh` the review is finished.
