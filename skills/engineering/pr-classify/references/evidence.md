# Evidence for auto-merge: what the author's PR carries

For the agent or person who opens the PR. A PR merges unattended only when an independent reviewer can reproduce every claim it depends on ([verdict.md](verdict.md)). The reviewer starts from what the PR body hands it. Anything the body doesn't show is a gap the reviewer has to close on its own, or a reason the PR waits for a person. So write the PR for the reviewer who never saw your session.

"All tests pass" says almost nothing. Give the command and what it printed.

## The PR body

1. **Link the spec if there is one.** The issue or spec file that asked for this, by full URL, with its acceptance criteria written before the PR is opened. Without one, the reviewer can only check that the change does what the body says.
2. **An `## Evidence` section**: a checklist the owner can skim, one plain sentence per claim, with the commands folded below for the reviewer.

````markdown
## Evidence

Head: <sha7>. Every command runs from a fresh clone of this head.

- ✅ <acceptance criterion from the issue; without one, what the change does> **[1]**
- ✅ <what could break and doesn't: existing data, callers, error path, boundary input, rollback> **[2]**
- ✅ <documented rule the diff touches>: <file:line that shows it>
- ✅ Full suite and typecheck: <N passed, M skipped> **[3]**
- ⚠️ <holds only in part, and why that is acceptable, e.g. the same 7 tests fail at base> **[4]**
- ⬜ Not run: <anything you could not run here, and why>

<details><summary>Commands to re-run</summary>

```bash
# [1] expect <what it printed: counts, exit code, the discriminating value> (at base: <...>)
<exact command>
# [2] expect <...>
<exact command>
```
</details>
````

## What makes a claim reproducible

- **Each spec line gets its own claim.** A criterion without one is unproven.
- **Risks are yours to find.** Try to break the change before the reviewer does. Cover existing data written by the old code, every caller, error and empty paths, boundary inputs, and what a revert restores. The reviewer adds what you missed, and each one it has to add is a claim you could have had.
- **Discriminating.** A test for new behavior fails at base and passes at head. Say so. A check that passes either way proves nothing.
- **At the right level.** Behavior needs a run (E3). Something that depends on a browser, a device, a real service or a real install needs the running thing (E4). If you can only show it in a safe copy, say which.
- **Runnable by someone else.** No local paths, secrets or state the reviewer can't recreate. A probe worth keeping is worth committing as a test.
- **Honest gaps.** List what you could not run under "Not run". A disclosed gap costs a review; a hidden one costs trust in every claim.

## Things that wait for a person whatever the evidence

The repo's protected paths (CI, agent rules, migrations, secrets: [policy.md](policy.md)), a change above the size limit, an irreversible effect, a departure from the spec. Keep them out of a PR you want merged unattended, or split them into their own PR.
