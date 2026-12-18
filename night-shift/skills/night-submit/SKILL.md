---
name: night-submit
version: 0.2.0
description: Submit an overnight coding job. Agree a fixed spec and an executable check with the owner, preflight them, then detach an unattended headless poteto-mode build that opens one PR, proves it against the check, and gets an independent pr-review verdict by morning.
argument-hint: "<repo dir or GitHub URL> [what to build]"
disable-model-invocation: true
---

# night-submit

This conversation is the night's only human gate. After `job.sh start` nobody answers, so every question the builder would ask has to be settled here or left to it on purpose. Get the spec and the check right and the rest runs on its own.

## Why each piece

- **The spec is fixed.** `job.sh new` copies it read-only. The builder decides where it is silent and logs the decision; it cannot ask. Write down the goal, the constraints, what is out of scope, and which choices are the builder's.
- **The check is what done means.** The driver runs `check.sh <checkout>` on a fresh clone of the PR head, so the builder's claim never counts. The check does its own setup from a fresh clone and exits 0 only when the spec is met.
- **Red at base, for the right reason.** A check that already passes, or fails for a missing `.env`, lets the whole night pass trivially. Preflight refuses a green baseline. Only the owner can tell a right red from a wrong one, so show them its output.
- **The spec lives in a GitHub issue.** pr-review builds its spec from the PR body and the issues it links, so the issue is how the reviewer sees the real requirements instead of the builder's summary. `job.sh new` puts the check there as well, so the reviewer runs what the owner meant by done. A night with no PR reports there too. GitHub only for now; Linear is not supported yet.
- **A repo-scoped token is the real boundary.** Deny rules are pattern matches. Store a fine-grained token for the one repo with `security add-generic-password -s night-shift -a <owner>/<repo> -w <token>`. Without it the build uses the owner's normal `gh` login, which reaches everything that login reaches. Preflight says which one is in use.

## Steps

1. Draft `spec.md` with the owner in the scratchpad, then write `check.sh` and run it on their checkout to see it fail.
2. `scripts/job.sh new <repo> spec.md check.sh [--issue <url>] [--allow-unprotected]`. Without `--issue` it opens the spec issue itself. Show the owner the whole preflight, the baseline output verbatim. A refusal names its reason. Fix it and run `new` again.
3. Once the owner confirms the red is the right red, run `scripts/job.sh start <job>`. Tell them to keep the lid open, on AC power or a battery above half, and that in the morning `scripts/job.sh status <job>`, `result.md` and the comment on the issue show the outcome, any failing checks, and what the builder decided where the spec was silent.
