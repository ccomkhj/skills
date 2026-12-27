# Merge decision for pr-classify and pr-review

Two classes. **auto-merge**: no person needs to look, and in a repo whose policy says so, [gate.sh](../scripts/gate.sh) merges it. **review required**: everything else, with the reasons that stop it.

Auto-merge is a narrow bar on purpose. An LLM reviewer's approval is the least reliable signal in the pipeline, and a merge nobody looked at is only as safe as the evidence behind it. So the bar asks for proof, not for the absence of objections. A gap means review required, not a smaller confidence.

## Who decides what

- **The reviewer** (pr-review's session, or pr-classify's classifier subagent) builds the **ledger**: every requirement and risk, the proof it obtained itself, and the issues that survived verification. It proposes a class.
- **gate.sh** makes the call. It checks the ledger against the bar below, adds the facts no model should judge (repo policy, protected paths, size, checks, head, conflicts) and records the class. It can only lower the reviewer's class, never raise it.

## The ledger: what must be true for this change to be safe?

One row per claim, in four kinds. Each kind answers one of the owner's questions.

| Kind | The question | Rows |
|---|---|---|
| `spec` | Does it do what the owner asked? | Each explicit requirement and acceptance criterion of the spec, one row each, and any acceptance check the spec gives. Only what must hold for this merge to be safe and right: see follow-ups below. Without a spec, what the PR body says the change does |
| `rule` | Does it follow the repo's written rules? | Each documented rule the diff touches (AGENTS.md, CLAUDE.md, CONTRIBUTING, ADRs, glossary). Only written rules: a smell or a preference is not a row |
| `risk` | What could break that the spec didn't mention? | The assumption whose failure would hurt most, then the others: existing data and callers, wire formats, flags, error paths, boundary inputs, rollback. Trace dependencies past the named callers |
| `check` | Did the code actually run? | The test suite and typecheck at the pinned head, and any check the spec names |

The author's [Evidence section](evidence.md) is where most rows start. Each one is a claim to reproduce, not a proof. Add every risk the author missed. A missing row is a gap, so list it.

**Follow-ups are not rows.** Some things a spec names can't be settled by this merge: a step done after it (a rollout, a run on customer data), or a question about the past (what caused an alert). No proof at this head could close them, so as rows they would block every such PR. List them as follow-ups with who does them. The code that will do the step is still a row.

## How did you verify it?

| Level | Evidence | Required for |
|---|---|---|
| E1 | Cite the lines that establish the fact | Inert changes such as prose |
| E2 | Trace the failure path and show why it cannot occur | Local, reversible refactors |
| E3 | Run real code with a discriminating input, expected vs actual | Behavior: business logic, data transformations, error paths |
| E4 | Observe it in a running application in a safe environment | Anything whose outcome depends on runtime integration: a browser, a device, a real service, a real install |

Each row records the level it **requires**, the **proof** the reviewer got at the pinned head, and a **result**:

- `proven`: the reviewer reproduced it at the required level or higher.
- `author`: holds on the author's evidence only, not reproduced.
- `decision`: holds technically, but a person must accept it (scope, intent, exposure, a departure from the spec). Only for something this change introduces and the spec leaves open. What the spec asks for is already decided, and what the base already does is not this PR's to ask. A missing spec is not a decision; a specific effect on users or data can be.
- `gap`: proof is missing or below the required level. Name what is missing and what you tried.
- `disproven`: it does not hold. Raise it as an issue too.

For destructive migrations, financial effects or tenant boundaries, require E3 at least, and E4 when integration decides the outcome. Never trigger a real irreversible effect to obtain evidence: such a change is review required.

## What breaks?

Try to disprove each candidate finding. Keep only defects this change introduces, backed by a reproduction, a written contract the code contradicts, or a concrete trace to a broken consumer. Risk is impact on users and data: **high** breaks production, corrupts or exposes data; **medium** is reachable, contained, recoverable wrong behavior; **low** has no current user impact. Omit preferences and speculation. A failure that also happens at base is not this PR's, unless the change makes it worse.

## The auto-merge bar

All must hold. The first column is what gate.sh checks.

| Checked by gate.sh | Condition |
|---|---|
| verdict | A verdict for exactly the live head, not stale, and well-formed: every field the gate reads has the right type and value. A malformed ledger is review required, never skipped |
| spec | If an issue or spec file predates the PR, the change matches it. If none does, there is nothing to match, so it is skipped and doesn't block. Text added later describes what was built, so it counts as none, as do dates that can't be established |
| ledger | Every row is `proven` at or above its required level, and at least one `spec` row exists |
| reviewers | Every reviewer in pr-review's experts.json finished, unless the review left it out and says why. Intruder can't be left out when an auth path changed. The review's report and run.sh's list from disk must agree. A verdict written by hand needs a finished classifier, and no listed reviewer unfinished |
| issues | None, at any risk. A low issue is cheap to fix before merge and easy to forget after |
| reasons | The reviewer named none |
| checks | Every required check (branch protection or ruleset) reported green on the head, and every other check finished green. A failure is excused only when the same check fails on the base too and is not required |
| state | Open, not a draft, merges cleanly, head unchanged since the pin |
| policy | The repo's `.claude/auto-merge.json` on the base branch allows it ([policy.md](policy.md)): within the size limit, no protected path touched |

Everything else is **review required**. Each reason says who can clear it:

- `author`: a commit can. A fix, a test, a reproduction the reviewer can run, the missing evidence. An unattended driver sends these back to the builder.
- `owner`: only a person can. A decision, a protected path, a change too large to merge unattended.

A change that departs from an explicit line of the spec is an `owner` reason: name the line and the behavior. The PR body disclosing it is the author's claim, not the owner's acceptance.

Name the smallest relevant location, the consequence, the decision and its owner when known:

> **review required** · owner: `billing/refunds.py:84` rounds each item. Should rounding happen per invoice? Totals can differ by a cent.
