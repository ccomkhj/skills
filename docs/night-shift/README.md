# night-shift

Submit a coding job in the evening. By morning there is one PR, built unattended, proven against the job's own check, with an independent review on it. If every claim it depends on was reproduced, the gate merges it (in a repo that opted in); otherwise it waits for you with the reasons named.

Design, evidence and sources for the two-class gate: [auto-merge-gate.md](./auto-merge-gate.md).

Three skills share one set of verdict rules ([verdict.md](../../skills/engineering/pr-classify/references/verdict.md)) and one gate ([gate.sh](../../skills/engineering/pr-classify/scripts/gate.sh)):

| Skill | When | What it does |
|---|---|---|
| [night-submit](../../skills/in-progress/engineering/night-submit) | Evening, with you | Agree a fixed spec and an executable check, preflight them, detach the job. The builder is told to earn auto-merge with [evidence](../../skills/engineering/pr-classify/references/evidence.md) |
| [pr-review](../../skills/engineering/pr-review) | Unattended | A fresh headless session builds the PR's ledger on its exact head: reproduces the author's evidence, adds the risks it missed, picks the expert reviewers the diff needs, verifies every finding. Then the gate decides. Started by the job driver, or by a hook on any `gh pr create` |
| [pr-classify](../../skills/engineering/pr-classify) | With you | Reuses pr-review's ledger for the head, runs the gate, and asks you for what only you can clear |

Two classes: **auto-merge** (every spec line, written rule and risk proven by the reviewer at the required level, every reviewer finished or was left out with a reason, no issue of any risk, checks green, policy allows) or **review required** (each reason says whether a commit or a person clears it).

## How a job runs

```mermaid
flowchart TD
    subgraph evening["Evening: you are here"]
        A["/night-submit<br/>spec.md + check.sh"] --> B{"Preflight<br/>check red at base?<br/>push rights, power, lid,<br/>a headless session runs"}
        B -- "a hard check fails" --> R(["refused"])
        B -- passes --> C["job.sh start<br/>detached under caffeinate"]
    end

    subgraph night["Night: nobody answers"]
        C --> D{"Open PR for the job branch,<br/>linking the spec issue,<br/>check green on a fresh clone?"}
        D -- no --> E["Build session<br/>claude -p /pstack:poteto-mode<br/>in the job's own clone"]
        E -- "session ends" --> D
        D -- yes --> F["pr-review run.sh<br/>fresh session, pinned head"]
        F --> G{"verdict.json<br/>for the live head?"}
        G -- "missing or stale" --> F
    end

    G -- yes --> Q{"gate.sh<br/>ledger + policy + checks"}
    Q -- "auto-merge,<br/>policy merge" --> M(["merged"])
    Q -- "auto-merge,<br/>observe mode" --> H(["ready"])
    Q -- "review required,<br/>a commit can clear it" --> X["Fix session<br/>the build session, resumed<br/>with the reasons"]
    X -- "session ends" --> D
    Q -- "review required,<br/>only a person can" --> I(["review"])
    E -- "builder writes blocked" --> J(["needs-human"])
    D -. "no progress twice,<br/>attempt cap, or deadline" .-> J

    M & H & I & J --> K["result.md<br/>+ one comment on the spec issue"]
```

The driver ([job.sh](../../skills/in-progress/engineering/night-submit/scripts/job.sh)) holds no memory of what it did. Each pass it asks what exists: a `blocked` file, an open PR, a passing check, a verdict. A crash, a reboot or a rerun therefore lands in the same place.

## Why it is built this way

- **The check is what done means.** The builder saying "done" counts for nothing. The driver runs `check.sh` on a fresh clone of the PR head. Preflight refuses a check that already passes at base, because that check cannot tell done from not done.
- **The spec lives in a GitHub issue.** pr-review reads the PR body and the issues it links. Linking the spec issue is how the reviewer sees your requirements instead of the builder's summary of them. The driver adds the check to the issue, so the reviewer can run it. A night that produced no PR reports there too.
- **The builder is pstack, not a new loop.** The build session is `/pstack:poteto-mode` with a short [kickoff](../../skills/in-progress/engineering/night-submit/references/kickoff.md) that adds only what a headless run lacks: never ask, one branch and one PR, the outward actions it may take by name, and "write `blocked` and stop" for anything else.
- **The driver is the loop.** A headless session that ends its turn exits. The driver resumes it until the PR is accepted, with one rule for every stage:
  - A bounded number of attempts and a wall-clock deadline.
  - Two attempts in a row that change neither the clone nor the decision log end the job.
  - A session that ends within a minute could not run (a usage limit, expired sign-in), so it only backs off. This is how a usage limit is survived without parsing its message. The session is timed, not the stage: a review first clones the repo, which could hide a session that died at once.
  - No stage outlives the deadline: each timeout is capped by the time left.
- **Only a script merges.** The review session proposes a class; [gate.sh](../../skills/engineering/pr-classify/scripts/gate.sh) checks the ledger, reads the repo's policy from the base branch, and merges pinned to the judged head. It can lower the review's class, never raise it.
- **A fix is one more build attempt.** When a reason is one a commit can clear (an issue, a failing check, missing evidence), the driver resumes the build session with those reasons ([fix.md](../../skills/in-progress/engineering/night-submit/references/fix.md)). The new head goes through the same check and a fresh review, under the same attempt cap, so there is no second loop to get wrong.
- **Preflight runs one tiny headless session with the build's flags.** A broken sign-in or a spent limit is then a refusal in the evening instead of a night of backoff.
- **The review never saw the build.** It runs in its own session and its own clone, on the pinned head. The driver trusts only `verdict.json` for the live head. It never decides from an exit code or from the PR comment, which anyone can post.
- **A resume or fix message grants nothing.** The driver cannot tell a safety pause from an ordinary stop, so it never answers yes.

## What the builder can reach

| Boundary | What it does | Limit |
|---|---|---|
| Own clone | Your working tree is never touched | Does not limit credentials |
| Repo-scoped token | Bounds what a push or `gh` call can reach | Only the build session uses it. The driver's own comment and the review use your normal login |
| No MCP servers | The build session starts with an empty MCP config | Does not cover the shell |
| Deny rules | Block merges and force-pushes | Pattern matches only, so treat them as accident guards |
| Branch protection | Stops a push to the default branch | Preflight refuses an unprotected default branch unless you pass `--allow-unprotected` |

Store the token in the Keychain, one entry per repo. Without one the build uses your normal `gh` login and the log says so.

```bash
security add-generic-password -s night-shift -a <owner>/<repo> -w
```

## Install

```bash
./sync.sh    # links night-submit, pr-review and pr-classify into ~/.claude/skills
```

The `hj-skills` plugin has the review hook built in ([switch it on](../../README.md#automatic-pr-review)). With `sync.sh` it goes in `~/.claude/settings.json` under both `hooks.PostToolUse` and `hooks.PostToolUseFailure`: a command that opens the PR and then fails on a later step still opened it. The path is the link, so it survives the skill moving inside this repo:

```json
{ "matcher": "Bash",
  "hooks": [{ "type": "command", "timeout": 10,
              "command": "$HOME/.claude/skills/pr-review/scripts/on-pr-created.sh" },
            { "type": "command", "timeout": 3600, "asyncRewake": true,
              "command": "$HOME/.claude/skills/pr-review/scripts/on-pr-created.sh --wait" }] }
```

The second one waits for the review and wakes the session that opened the PR to run `triage-review` on it. Leave it out to start triage yourself.

The driver sets `PR_REVIEW_HOOK_OFF=1` for the build session and starts the review itself, after the check passes. Otherwise the hook would review a branch the builder is still pushing to.

Needs: `gh` (authenticated), `jq`, `perl`, the pstack plugin, and macOS (`caffeinate`, `pmset`, Keychain). Run `claude setup-token` once so the sign-in outlasts the night.

## Use

```bash
/night-submit <repo dir or GitHub URL>          # evening
job.sh status [job]                             # morning
job.sh resume <job>                             # after a reboot
```

A job lives in `~/.cache/night-shift/<job>/`. `result.md` has the outcome, the PR's failing checks and the builder's decisions; `attempts.log` every step, `decisions.md` the builder's choices.

| End state | Meaning |
|---|---|
| `merged` | Auto-merge, and the repo's `.claude/auto-merge.json` says `merge`: the gate merged it, pinned to the reviewed head |
| `ready` | Auto-merge in an observe-mode repo: everything proven, merging stays yours |
| `review` | Check passes; what stops auto-merge needs a person (a decision, a protected path, size). `result.md` lists it |
| `needs-human` | Blocked, or out of attempts or time with reasons a commit could have cleared still open |
| `failed` | The job directory itself is broken |

## Status

Measured so far:

- Headless poteto-mode built a real change end to end on a rehearsal remote: 4 commits, check green on a fresh clone, 21 minutes, including one kill and resume.
- The driver's rules pass 79 stub tests, the fix loop, the merged (never rebuilt) and review end states, pending reasons judged again and a review that cannot run among them: `bash tests/night-shift/job_test.sh </dev/null` (on Linux, shim `caffeinate` and `uuidgen`).
- The gate passes 146 stub tests: every ledger shortfall, malformed ledgers, reviewers that failed, are missing or were skipped without a reason, a tampered run dir, protected paths, size, policy from the live base branch, required checks that never reported, checks excused only when red at base and not required, a refused merge: `bash tests/night-shift/gate_test.sh`.
- The list of who reviewed passes 67 fixture tests, a reviewer that was never started, one that never finished, one that died on an API error and unreadable records among them: `bash tests/night-shift/reviewers_test.sh`.
- The gate ran read-only against 8 real reviewed PRs: none would have auto-merged, against 5 old Merge verdicts ([retro](./auto-merge-gate.md#retro-your-last-8-reviewed-prs-under-the-new-gate)).
- One real feature job (two recipe keys, +802 lines, 7 files) ran in 47 minutes and ended `review`: build 21 min in two attempts, check green on a fresh clone, review 17 min. The build session was killed mid-work and resumed by the driver; the driver was killed mid-review and `job.sh resume` waited for the orphaned review instead of starting a second one. One comment on the spec issue.
- One real job ran end to end on battery: build 7 min, check green on a fresh clone of the PR head, real pr-review verdict Merge read from `verdict.json`, end state `ready`, 15 minutes in all, one build attempt, one review.
- Preflight ran against real GitHub and refused a job on battery power (the rule then; a battery above half now passes).

Not yet done:

- The fix loop on a real PR. Only stubs have driven it: the real job's verdict was Review.
- An unattended merge on a real repo. No repo has `.claude/auto-merge.json` yet, so every repo is in observe mode.
- A job of several hours. The largest real job took 47 minutes.
- Linear issues as the spec. GitHub issues only.
- A real usage-limit exit, the codex seat under headless, and a full-night run are untested.
- Relaunch after a reboot is manual (`job.sh resume`).
