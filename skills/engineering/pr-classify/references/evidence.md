# Evidence for auto-merge: what the author's PR carries

For the agent or person who opens the PR. A PR merges unattended only when an independent reviewer can reproduce every claim it depends on ([verdict.md](verdict.md)). The reviewer starts from what the PR body hands it. Anything the body doesn't show is a gap the reviewer has to close on its own, or a reason the PR waits for a person. So write the PR for the reviewer who never saw your session.

"All tests pass" says almost nothing. Give the command and what it printed.

## The PR body

1. **Link the spec if there is one.** The issue or spec file that asked for this, by full URL, with its acceptance criteria written before the PR is opened. Without one, the reviewer can only check that the change does what the body says.
2. **An `## Evidence` section**: one row per claim, in the ledger's kinds.

```markdown
## Evidence

Head: <sha7>. Every command runs from a fresh clone of this head.

| Kind | Claim | Command | Result |
|---|---|---|---|
| spec | <acceptance criterion, quoted or named from the issue; without one, what the change does> | `<exact command>` | <what it printed: counts, exit code, the discriminating value> |
| risk | <what could break: existing data, callers, error path, boundary input, rollback> | `<command or test name>` | <result; for a test, that it fails at base> |
| rule | <documented rule the diff touches> | <file:line that shows it> | <holds> |
| check | Full suite and typecheck | `<command>` | <N passed, M skipped; at base: ...> |

Not run: <anything you could not run here, and why>. Empty if none.
```

## What makes a row reproducible

- **Each spec line gets its own row.** A criterion without a row is unproven.
- **Risks are yours to find.** Try to break the change before the reviewer does. Cover existing data written by the old code, every caller, error and empty paths, boundary inputs, and what a revert restores. The reviewer adds what you missed, and each one it has to add is a row you could have had.
- **Discriminating.** A test for new behavior fails at base and passes at head. Say so. A check that passes either way proves nothing.
- **At the right level.** Behavior needs a run (E3). Something that depends on a browser, a device, a real service or a real install needs the running thing (E4). If you can only show it in a safe copy, say which.
- **Runnable by someone else.** No local paths, secrets or state the reviewer can't recreate. A probe worth keeping is worth committing as a test.
- **Honest gaps.** List what you could not run under "Not run". A disclosed gap costs a review; a hidden one costs trust in every row.

## Things that wait for a person whatever the evidence

The repo's protected paths (CI, agent rules, migrations, secrets: [policy.md](policy.md)), a change above the size limit, an irreversible effect, a departure from the spec. Keep them out of a PR you want merged unattended, or split them into their own PR.
