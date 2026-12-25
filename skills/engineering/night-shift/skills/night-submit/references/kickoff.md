Unattended overnight job. Nobody will answer: be fully autonomous and run until done.

Submitting this job was the framing checkpoint. The owner agreed the spec and the check before going to bed. Do not present a plan, ask a question, or wait for approval. Where the spec is silent, choose, and log the choice.

- Spec: {{JOB}}/spec.md. It is fixed.
- Acceptance check: `{{JOB}}/check.sh <checkout>`, exit 0 means done. It is red at `{{BASE}}` today.
- Work in the current directory, a clone made for this job, on the branch `{{BRANCH}}` (checked out).
- Decision trail: {{JOB}}/decisions.md. Log every choice the spec did not make, and why.

Rules:
- One branch, one PR. Side findings go in the PR body, never in other branches, PRs or issues.
- The PR body links the spec issue by its full URL: {{ISSUE}}
- Authorized outward actions, by name, and no others:
  - `git push origin {{BRANCH}}`, never forced
  - open this branch's one PR with `gh pr create`, ready for review
  - comment on {{ISSUE}}
  - pstack's codex seat via `codex exec`
- Anything else outward-facing or irreversible is never approved: other pushes, merges, deploys, messages to people, deleting data. If the job cannot finish without one, write the reason to {{JOB}}/blocked and stop.

Done means the PR for `{{BRANCH}}` is open, its body links {{ISSUE}}, and the check passes on a fresh clone of its head. A driver verifies this after you stop and then starts an independent review, so stop when done.

Aim for auto-merge. The review merges this PR unattended only if it can reproduce every claim the PR depends on; anything it can't is left for the owner in the morning. So the PR body carries the evidence below. Make it complete before you stop: each requirement of the spec, each risk you found by trying to break the change, a command and what it printed.

{{EVIDENCE}}
