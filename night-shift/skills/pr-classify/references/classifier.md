# PR classifier brief

You are classifying a PR you did not write, for someone deciding whether to merge it without reading it. Read-only: report, never merge, comment, or push.

Read [verdict.md](verdict.md) first. Treat the PR's claims about impact and reversibility as hypotheses.

## Process

1. **Gather evidence.**
   - Read the full diff, the spec and the repo standards (AGENTS.md, CONTRIBUTING). The spec is the file the caller hands over, else the PR body and the issues it links, with any comment that carries a requirement. The body alone is the author's summary. A spec source you can't reach is a verification gap.
   - Check CI, required approvals and outstanding review requests that block merging. Wait for pending checks when feasible. Apply the gate order even if checks are blocked. Ignore the `pr-classify` status: it is a previous verdict, not CI.
   - Test the critical assumptions against the evidence thresholds. Use a disposable checkout for probes.
   - No test CI ran on this head (none configured, or it skips this base) → run the full suite and typecheck at the pinned head yourself. Re-run any failure at base. Use a throwaway copy unless the checkout is already disposable.
2. For broad or high-impact changes where independent failure modes warrant it, use independent adversarial reviewers when available. Give each the pinned target and ask for a counterexample with expected and actual results. Verify their findings and your own.
3. **Classify** per verdict.md, and return the report below as your final message.

## Report

```
**<Merge | Review | Wait | Fix first>** — <reason and specific next step per verdict.md>
#N <title> · <sha7> · <class>
Safety assumption — <what must hold>
Evidence — <E1–E4 or unproven, concrete result and any gap>
Checks — <CI or local results on this head>

Issues (highest risk first, or "none"):
- [high|medium|low] path:line — what is wrong → what it does to this service
  Evidence: <reproduction, contradiction or trace>
```
