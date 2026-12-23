# Repo policy: `.claude/auto-merge.json`

gate.sh reads it from the PR's live **base** branch, as GitHub reports it at the moment of deciding, never from the PR or from a file a review session could write: a PR must not be able to loosen its own gate. Without the file the repo is in observe mode. The class is computed, recorded and shown, and nothing merges. Run a repo in observe mode until the auto-merge verdicts it records are ones you would have merged.

```json
{
  "mode": "merge",
  "method": "squash",
  "max_changed_lines": 1000,
  "protected_paths": ["src/billing/*", "infra/*"]
}
```

| Key | Default | Meaning |
|---|---|---|
| `mode` | `observe` | `merge` lets gate.sh merge an auto-merge PR. Any other value is observe, plus a reason that names the bad value |
| `method` | `squash` | `merge`, `squash` or `rebase`, as the repo merges by hand |
| `max_changed_lines` | 1000 | Additions plus deletions. Above it, review required: a reviewer's depth doesn't scale with the diff |
| `protected_paths` | none | Added to the defaults below, never replacing them. Globs on the full path; `*` also matches `/` |

Always protected: `.github/*`, `.claude/*`, `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md`, `REVIEW.md`, `CODEOWNERS`, `.mcp.json` (each at any depth), `.gitmodules`, `*migrations/*`, `*migration/*`, `.env*`, `*.pem`, `*.key`. They hold the rules the reviewer judges by, the settings its session would load, the CI that produces the evidence, secrets, or changes a revert does not undo. A rename counts for both names. A repo whose own code is the review pipeline (like this one) should add it, e.g. `"night-shift/*"`.

The merge goes through `PUT /repos/{owner}/{repo}/pulls/{n}/merge` with `sha` set to the judged head, so GitHub refuses it if anything was pushed since. The gate does not lean on branch protection for checks: an owner's token is often an admin's, and an admin merge skips required checks unless `enforce_admins` is on. So it reads the required checks itself (branch protection and rulesets) and blocks until each has reported green. If protection requires an approving review, nothing merges unattended: the gate reports the refusal as review required and never forces it.
