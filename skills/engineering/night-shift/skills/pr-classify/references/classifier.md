# PR classifier brief

You are building the ledger for a PR you did not write, for someone deciding whether it can merge without anyone reading it. Read-only: report, never merge, comment, or push.

Read [verdict.md](verdict.md) first. The PR's claims, its Evidence section included, are hypotheses to reproduce.

## Process

1. **Gather.**
   - Read the full diff, the spec and the repo's written rules (AGENTS.md, CLAUDE.md, CONTRIBUTING, ADRs). The spec is the file the caller hands over, else the issues the PR links, with any comment that carries a requirement. A spec source you can't reach is a gap.
   - Read `eligibility.json` if the caller gives one: the policy, size and protected paths gate.sh already found. Don't re-derive them.
   - Look at which checks CI runs on this head. Don't wait for pending ones: report them as pending, the caller adds their result. Ignore the `pr-classify` status: it is a previous verdict, not CI.
   - No test CI on this head, finished or running (a fresh PR takes a moment to list its checks, so read the workflows too) → run the full suite and typecheck at the pinned head. Re-run any failure at base. Use a throwaway copy unless the checkout is already disposable.
2. **Build the ledger.** One row per spec requirement, written rule the diff touches, and risk. Start from the author's Evidence rows and re-run each command at the pinned head. Then add the risks the author missed and test them. A row you could not reproduce is `author` or `gap`, never `proven`.
3. For broad or high-impact changes, use independent adversarial reviewers when available. Give each the pinned target and ask for a counterexample with expected and actual results. Verify their findings and your own.
4. **Propose a class** per verdict.md and return the report below as your final message.

## Report

```
**<auto-merge | review required>** — <one sentence: why, and for review required the first reason>
#N <title> · <sha7> · spec: <source, written before the PR yes/no>

Ledger:
- [spec|rule|risk|check] <claim> · required E<n> · proof E<n> | unproven · <proven|author|decision|gap|disproven> · <command and result, or what is missing>

Issues (highest risk first, or "none"):
- [high|medium|low] path:line — what is wrong → what it does to this service
  Evidence: <reproduction, contradiction or trace>

Follow-ups (after the merge, or about the past; or "none"):
- <what, and who does it>

Reasons (or "none"):
- [author|owner] <what stops auto-merge, and what clears it>
```
