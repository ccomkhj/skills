# Verdict: issues, risk, confidence, class

The one place these rules live, for `/pr-classify` and `/pr-review`. A reviewer that cries wolf gets skimmed, and then its one real catch is skimmed too. So every finding, yours or another reviewer's, is only a **candidate**, and the PR sees just the ones proven wrong.

## Issue: a candidate that survives verification

Try to **disprove** each candidate against the pinned head. Keep it only with evidence that the code at head is wrong:

- **Reproduced**: the command, test, query or input you ran, and its actual output.
- **Contradicted**: the contract (spec line, doc, type, documented repo rule) quoted next to the head line that breaks it. The head line must break the rule's words. A principle that needs interpreting first ("keep it DRY", "crash early") is a preference.
- **Traced**: the caller, importer or consumer at head that the change breaks, by `path:line`.

Not issues, so drop them: smells and "possible X", naming and style preferences, "could be simpler", suggestions with no wrong behavior, anything pre-existing or outside what the diff changes, anything tooling enforces. Missing tests and absent CI aren't defects in the code. They lower confidence instead.

Neither proven nor disproved → **unresolved**. It isn't raised. It lowers confidence and is named there.

The same defect found by several lenses is one issue that names every lens: agreement between lenses is corroboration, not a second issue.

## Risk (per issue): what it does to this service if merged

Judge it by this service's real blast radius (its users, data and tenants), not by the worst case for code like this in general. Torn between two levels → the higher one.

| Risk | Merging it would… |
|---|---|
| high | break, corrupt or expose production |
| medium | give wrong behavior that a user or caller can hit, contained and recoverable |
| low | be wrong with no user-visible effect today: a false doc, an unreachable edge |

High-risk examples. Use them to calibrate, not as a checklist:

- Data: destructive migration with no backfill or rollback, wrong `WHERE`/`DELETE`, writes to the wrong table or tenant.
- Unguarded one-way door: irreversible schema change; external side effects (emails, payments, deletes) without a flag or dry run.
- Security: committed secret, auth/authz bypass, injection, PII in logs, widened permissions.
- Runtime: crash on a hot path, broken import, changed contract consumers rely on (API, event schema, CLI flags) with no migration.
- Config: prod pointing at dev resources, required env var with no default, risky flag defaulting on.
- Resources: unbounded loop/query/memory, missing timeout on an external call.
- CI: failing checks, or tests edited to pass instead of the code fixed.

## Confidence (per PR): how confidently this head can be accepted

High means: merged unread, an incident would surprise you. It asks for evidence the change is safe, not proof the PR is perfect, or it is never reached and the class never says *safe*.

| Confidence | When |
|---|---|
| high | Positive evidence of all of these: the suite passes at the head; the changed behavior is exercised by a test or self-evidently inert (docs, comments, test-only); every touched caller traced; a two-way door, or a one-way door with a guard (flag, dry run, migration with rollback); no issue above low risk and no unresolved candidate that could be medium or high |
| medium | Not high, and no issue above low risk: an untested changed path, untraced callers, an unguarded one-way door, an unresolved medium-risk candidate, an incomplete part |
| low | A medium- or high-risk issue, an unresolved high-risk candidate, or too little evidence to judge (a diff too tangled to trace, a reviewer failed) |

Low-risk issues don't lower confidence; they are listed as follow-ups. A risk the issue already carries isn't counted twice.

Not gaps, so they don't lower confidence:
- **Suite run by the reviewer.** "Passes at the head" means CI green; when no test CI ran on this head (none configured, or it doesn't trigger for this base), the reviewer's own full suite and typecheck at the pinned head is the same evidence from another runner. It never overrides red or pending CI.
- **Failures that also fail at base.** Run them at base to show it; they aren't this PR's.
- **Trade-offs the spec states.** Policy is the author's call, not an unresolved candidate.
- **The author's own evals or checks** not re-run, and weak but present tests.

## Class (for the status)

The class keeps the bar asymmetric: a wrong *safe* ships an incident, while a wrong *nice to review* costs a human ten minutes.

| Class | When |
|---|---|
| reject to merge | any high-risk issue |
| safe to merge | confidence high (low-risk issues ride along as follow-ups) |
| nice to review | everything else |

## Calibration

Every few weeks, check PRs rated high for reverts and hotfixes. Any found → tighten the high row; none, and most PRs still medium → loosen it.
