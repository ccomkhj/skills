# Merge decision for pr-classify and pr-review

## What must be true for this change to be safe?

Identify the assumption whose failure would cause the most harm. Include additional independent assumptions when one cannot cover the change. Trace consequential dependencies beyond named callers, including persisted data, wire formats, flags and downstream consumers. Check what rollback actually restores.

## How did you verify it?

For each assumption, report the strongest evidence obtained at the pinned head. Mark it **unproven** if the evidence falls short. A green suite alone says little about an untested assumption.

| Level | Evidence | Minimum for |
|---|---|---|
| E1 | Cite source lines establishing the fact | Inert changes such as prose |
| E2 | Trace the failure path and show why it cannot occur | Local, reversible refactors |
| E3 | Run real code with a discriminating input and compare expected and actual results | Business logic, data transformations and other behavior changes |
| E4 | Observe the behavior in a running application in a safe environment | Safety that depends on runtime integration |

For destructive migrations, financial effects or tenant boundaries, require at least E3 and verify safeguards. Use E4 when integration determines the outcome. Never trigger real irreversible effects to obtain evidence.

## What breaks?

Try to disprove each finding. Keep only defects introduced by the change, backed by a reproduction, an explicit contract contradicted by the code, or a concrete trace to a broken consumer. Cite the command and result or relevant lines. Rerun proposed reproductions when safe. Group findings by root cause and credit each contributing review lens.

Judge impact on actual users, data and tenants. **High** breaks production, corrupts data or exposes it. **Medium** causes reachable, contained and recoverable wrong behavior. **Low** is a factual error with no current user impact and can follow up after merge. Omit preferences and speculation. Missing evidence is a verification gap.

## What still needs a person?

First consult contracts and tests, trace dependencies and try a focused reproduction. Apply the first matching gate. Keep the GitHub class verbatim.

| Action | Gate | Class |
|---|---|---|
| Fix first | Proven high-risk defect, unguarded irreversible effect or required check broken by this PR | reject to merge |
| Wait | Required checks blocked or pending, or necessary technical verification incomplete | nice to review |
| Review | Mandatory approval, medium impact needing acceptance, or a material decision only a person can resolve | nice to review |
| Merge | Checks clear, assumptions meet their minimum, effects reversible or guarded, and no material risk remains unresolved | safe to merge |

**Wait** names the missing proof and how to obtain it. **Fix first** names the correction and how to verify it. Reassess after either clears. A failure reproduced at base is unrelated unless this change worsens it. Never bypass required checks.

A change that departs from an explicit line of the spec is **Review** at least, never dropped: name the line and the behavior. The PR body disclosing it is the author's claim, not the owner's acceptance.

**Review** names the smallest relevant location, consequence, decision and owner if known. State any required approval policy. If the missing fact is intended behavior or acceptable exposure, ask for that decision directly. **Merge** explicitly says no human review is needed.

> **Review** — `billing/refunds.py:84` rounds each item. Can the billing owner confirm whether rounding should happen per invoice? The totals can differ by a cent.
