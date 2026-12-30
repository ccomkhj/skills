---
name: triage-review
version: 1.2.0
description: Sort review feedback (PR threads, a pasted review, or this session's own fix list) into Fix / Skip / Decide with evidence; on "go", fix, push and reply on each thread.
argument-hint: "[PR URL | PR number | pasted review | blank = this session's fix list]"
disable-model-invocation: true
---

# triage-review

Reviewers over-report: Codex, pr-review, colleagues and this agent's own proposals all make every finding read as urgent. Fixing everything costs scope creep and churn. Skipping on instinct ships real bugs. The user wants only what **really** needs doing, each verdict backed by **evidence**. The reviewer's confidence doesn't count as evidence, and neither does yours.

## Input

- **PR URL or number**: fetch unresolved review threads, review bodies and PR comments ([references/github.md](references/github.md)). A thread that already has a reply may be settled; read it before triaging.
- **Pasted review**: each distinct claim is one item.
- **No argument**: the fix/improve list this session proposed. Judge it like a stranger's list. Your own proposals are the easiest to over-trust.

## Verdicts

Every item gets exactly one:

- **Fix**: a real defect, shown by quoting the code path (`file:line`) or by running the case. When a claim is cheap to reproduce, reproduce it, because a verdict read off code that could have been run is a guess.
- **Skip**: speculative, not reproducible after trying, already present on the base branch (out of scope; offer a ticket), or costing more than it's worth. Give a one-line reason the reviewer would accept.
- **Decide**: a behaviour or product trade-off where both sides hold up. Give the options and your recommendation; the user makes the call.

Judge the reviewer's proposed fix separately from the claim. A real defect often comes with the wrong fix; when a better one exists, the Fix item uses yours.

## Report

First line: `N Fix · N Skip · N Decide`. Then one table:

| # | Claim (≤10 words) | Verdict | Evidence | Fix size |

Then the Decide items with their options. If triage turned up a check worth more than any review item (e.g. a dry run on prod data nobody asked for), name it in one line. Then **stop and wait for "go"**; the user may move items between buckets.

## On "go"

1. Apply the Fix items and any Decide items the user settled. Run the repo's checks.
2. Commit and push to the PR branch. If the PR body has an `## Evidence` section, bring it up to the new head: rerun what the fixes touch and correct its SHA, counts and claims.
3. PR input only: reply once on every triaged thread or review, `Fixed in <sha>: <what>` or `Skipped: <reason>`, under the 🐦 line from [references/github.md](references/github.md). Leave threads unresolved, because closing them is the reviewer's call.

Done when every item has a verdict, every Fix is pushed, and (for a PR) every item has its reply.
