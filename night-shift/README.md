# night-shift

Submit a coding job in the evening. By morning there is one PR, built unattended, proven against the job's own check, with an independent review verdict on it. Nothing merges unattended.

Three skills share one set of verdict rules:

| Skill | When | What it does |
|---|---|---|
| [night-submit](./skills/night-submit) | Evening, with you | Agree a fixed spec and an executable check, preflight them, detach the job |
| [pr-review](./skills/pr-review) | Unattended | A fresh headless session reviews a PR's exact head commit and leaves a verdict. Started by the job driver, or by a hook on any `gh pr create` |
| [pr-classify](./skills/pr-classify) | With you | The same classifier in your session, then asks before merging |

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

    G -- Merge --> H(["ready"])
    G -- Review --> I(["review"])
    G -- "Fix first" --> X["Fix session<br/>the build session, resumed<br/>with the review's issues"]
    X -- "session ends" --> D
    G -- Wait --> J(["needs-human"])
    E -- "builder writes blocked" --> J
    D -. "no progress twice,<br/>attempt cap, or deadline" .-> J

    H & I & J --> K["result.md<br/>+ one comment on the spec issue"]
```

The driver ([job.sh](./skills/night-submit/scripts/job.sh)) holds no memory of what it did. Each pass it asks what exists: a `blocked` file, an open PR, a passing check, a verdict. A crash, a reboot or a rerun therefore lands in the same place.

## Why it is built this way

- **The check is what done means.** The builder saying "done" counts for nothing. The driver runs `check.sh` on a fresh clone of the PR head. Preflight refuses a check that already passes at base, because that check cannot tell done from not done.
- **The spec lives in a GitHub issue.** pr-review reads the PR body and the issues it links. Linking the spec issue is how the reviewer sees your requirements instead of the builder's summary of them. The driver adds the check to the issue, so the reviewer can run it. A night that produced no PR reports there too.
- **The builder is pstack, not a new loop.** The build session is `/pstack:poteto-mode` with a short [kickoff](./skills/night-submit/references/kickoff.md) that adds only what a headless run lacks: never ask, one branch and one PR, the outward actions it may take by name, and "write `blocked` and stop" for anything else.
- **The driver is the loop.** A headless session that ends its turn exits. The driver resumes it until the PR is accepted, with one rule for every stage:
  - A bounded number of attempts and a wall-clock deadline.
  - Two attempts in a row that change neither the clone nor the decision log end the job.
  - A session that ends within a minute could not run (a usage limit, expired sign-in), so it only backs off. This is how a usage limit is survived without parsing its message. The session is timed, not the stage: a review first waits for CI, which would hide a session that died at once.
  - No stage outlives the deadline: each timeout is capped by the time left.
- **A fix is one more build attempt.** On "Fix first" the driver resumes the build session with the review's issues and failed checks ([fix.md](./skills/night-submit/references/fix.md)). The new head goes through the same check and a fresh review, under the same attempt cap, so there is no second loop to get wrong.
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

The review hook goes in `~/.claude/settings.json` under `hooks.PostToolUse`. The path is the link, so it survives the skill moving inside this repo:

```json
{ "matcher": "Bash",
  "hooks": [{ "type": "command", "timeout": 10,
              "command": "$HOME/.claude/skills/pr-review/scripts/on-pr-created.sh" }] }
```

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
| `ready` | Check passes and the review says Merge. Merging stays yours. A check the review judged unrelated can still be red: `result.md` lists it |
| `review` | Check passes and the review asks for a human look at a named decision |
| `needs-human` | Blocked, out of attempts or time (the review's open issues are listed), or the review says Wait |
| `failed` | The job directory itself is broken |

## Status

Measured so far:

- Headless poteto-mode built a real change end to end on a rehearsal remote: 4 commits, check green on a fresh clone, 21 minutes, including one kill and resume.
- The driver's rules pass 68 stub tests, the fix loop and a review that cannot run among them: `bash tests/job_test.sh </dev/null`.
- One real feature job (two recipe keys, +802 lines, 7 files) ran in 47 minutes and ended `review`: build 21 min in two attempts, check green on a fresh clone, review 17 min. The build session was killed mid-work and resumed by the driver; the driver was killed mid-review and `job.sh resume` waited for the orphaned review instead of starting a second one. One comment on the spec issue.
- One real job ran end to end on battery: build 7 min, check green on a fresh clone of the PR head, real pr-review verdict Merge read from `verdict.json`, end state `ready`, 15 minutes in all, one build attempt, one review.
- Preflight ran against real GitHub and refused a job on battery power (the rule then; a battery above half now passes).

Not yet done:

- The fix loop on a real PR. Only stubs have driven it: the real job's verdict was Review.
- A job of several hours. The largest real job took 47 minutes.
- Linear issues as the spec. GitHub issues only.
- A real usage-limit exit, the codex seat under headless, and a full-night run are untested.
- Relaunch after a reboot is manual (`job.sh resume`).
