# Skills

My personal [Agent Skills](https://docs.claude.com/en/docs/claude-code/skills) for Claude Code (most also work in Codex, Gemini CLI, …).

Each folder is one skill: a `SKILL.md` (what the agent reads) plus optional `references/`, `scripts/` and `agents/`. Four folders, `long-haul`, `dual-haul`, `product-bridge` and `night-shift`, are **plugins** that bundle several skills under `skills/`. Full details are in each `SKILL.md`.

## Long-horizon & multi-agent loops

Orchestrators that keep working toward a goal over many turns.

### long-haul — solo goal loop (plugin, v1.2.0)

| Skill | Description |
|-------|-------------|
| [long-haul](./long-haul) | Orchestrator: spec → `/goal` → loop in a git worktree, keeping only measured wins, until the goal holds |
| [haul-spec](./long-haul/skills/haul-spec) | 1. Turn the ask into a verifiable spec (`.longhaul/SPEC.md`) |
| [haul-goal](./long-haul/skills/haul-goal) | 2. Turn the spec into a `/goal` completion condition |
| [haul-loop](./long-haul/skills/haul-loop) | 3. Per-turn explore/exploit loop; `--background` runs overnight |
| [haul-ship](./long-haul/skills/haul-ship) | 4. Report goal vs. achieved, commit, open a PR |

### night-shift — overnight job to reviewed PR (plugin, v0.7.0)

Submit a job in the evening; by morning one PR exists, built unattended by pstack, proven against the job's own check, with an independent review. A two-class gate merges it only if every claim was reproduced and the repo opted in. [How it works, with a diagram](./night-shift/README.md).

| Skill | Version | Description |
|-------|---------|-------------|
| [night-submit](./night-shift/skills/night-submit) | 0.4.0 | Agree a fixed spec and an executable check, preflight them, and detach the overnight build, briefed to earn auto-merge with reproducible evidence. `/night-submit <repo>` |
| [pr-review](./night-shift/skills/pr-review) | 2.2.0 | A fresh headless session builds a PR's ledger on its exact head: reproduces the author's evidence, adds the risks it missed, checks spec and written rules, raises only verified issues. One PR comment, inline findings, and a `verdict.json`; then the pr-classify gate decides. Started by the job driver or by a hook on `gh pr create`. The session never merges |
| [pr-classify](./night-shift/skills/pr-classify) | 2.1.1 | Two classes: auto-merge or review required. A deterministic gate checks the reviewer's ledger, repo policy (read from the base branch), protected paths, size and checks; merges pinned to the head only where the repo opts in. Reuses pr-review's ledger. `/pr-classify [PR]` |

### dual-haul — Claude-vs-Codex race (plugin, v1.0.0)

| Skill | Description |
|-------|-------------|
| [dual-haul](./dual-haul) | Orchestrator: Claude and Codex race round by round in separate worktrees; the measured winner is merged and shipped |
| [dual-understand](./dual-haul/skills/dual-understand) | 1. Brainstorm what to improve |
| [dual-goal](./dual-haul/skills/dual-goal) | 2. Turn it into a `/goal` condition |
| [dual-loop](./dual-haul/skills/dual-loop) | 3. Per-turn race: two implementers, judge, merge the winner |
| [dual-report](./dual-haul/skills/dual-report) | 4. Report results and who won each round |
| [dual-ship](./dual-haul/skills/dual-ship) | 5. Commit, open a PR, clean up worktrees |

### Bounded consultation & optimization

| Skill | Version | Description |
|-------|---------|-------------|
| [pair-consult](./pair-consult) | 2.0.0 | Second opinion from the other CLI: you propose, a headless Codex/Claude reviewer critiques it cold (review → respond → re-review), then you decide |
| [sub-consult](./sub-consult) | 2.0.0 | Faster pair-consult: a panel of reviewers (defined in `panel.toml`) runs in parallel |
| [pair-optimize](./pair-optimize) | 1.1.0 | Speed up a SQL query or hot Python path; a win is kept only if it is faster **and** gives identical output |
| [pair-ratchet](./pair-ratchet) | 1.0.0 | Repeat pair-optimize on the next bottleneck until no more wins |
| [triage-review](./triage-review) | 1.0.0 | Sort review feedback (PR threads, a pasted review, your own fix list) into Fix / Skip / Decide, each with evidence; on "go", fix, push and reply on each thread. `/triage-review [PR]` |

```
/pair-consult [what the reviewer should judge, or a new question] [--number 7] [--effort high|xhigh]
/sub-consult  "<question>" [--number 3]
```

## Product design

### product-bridge — problem to developer handoff (plugin, v0.1.0)

Five stages for a PM working on an existing Next.js/React app. Each runs alone; together they share one record in `.productbridge/<ID>/`.

| Skill | Description |
|-------|-------------|
| [pb-define-problem](./product-bridge/skills/pb-define-problem) | 1. Problem brief: observations, hypotheses and assumptions kept apart |
| [pb-explore-wireframes](./product-bridge/skills/pb-explore-wireframes) | 2. 2–3 different flows for the same task (Figma if available) |
| [pb-validate-direction](./product-bridge/skills/pb-validate-direction) | 3. Research plan or evidence matrix, plus your decision |
| [pb-build-prototype](./product-bridge/skills/pb-build-prototype) | 4. Prototype on a `pb/` branch in the real app |
| [pb-developer-handoff](./product-bridge/skills/pb-developer-handoff) | 5. Behavior spec, acceptance criteria, issue draft |

## Database evolution

| Skill | Version | Description |
|-------|---------|-------------|
| [to-dbml](./to-dbml) | 1.0.0 | Turn ORM models, migrations, SQL or a live DB into a validated [DBML](https://dbml.dbdiagram.io/docs) snapshot, with version history and migration diffs. `/to-dbml` |

## Problem framing & plan review

| Skill | Version | Description |
|-------|---------|-------------|
| [first-principles](./first-principles) | 1.0.0 | Clarify a problem before planning, one source-checked question at a time |
| [socrates](./socrates) | 1.0.0 | Find a recurring belief in your past prompts and question it Socratically. `/socrates` |
| [step-by-step](./step-by-step) | 1.1.0 | Explain a codebase or process as groups of blocks, each with a technical and a plain-language explanation |
| [deassemble](./deassemble) | 1.3.0 | Like step-by-step, but actually runs the code and builds an interactive report from what it observed |
| [ai-tutorial](./ai-tutorial) | 1.6.0 | Teach an AI/ML concept or connected system as an interactive HTML lesson or walkthrough. `/ai-tutorial <concept>` |

## Skill & MCP hygiene

| Skill | Version | Description |
|-------|---------|-------------|
| [manage-context](./manage-context) | 1.4.0 | See what fills your context window, switch each skill, plugin, MCP server or tool on or off, and remove redundant skill installs. `/manage-context` |
| [scan-sessions-and-learn](./scan-sessions-and-learn) | 1.7.1 | Review recent sessions for recurring workflows and friction, and route each lesson to the right fix |
| [organize-skill-mcp](./organize-skill-mcp) | 1.0.0 | Scan skill and MCP configs across tools (Claude, Cursor, Codex, …) and suggest cleanup |
| [find-overlapping-skills](./find-overlapping-skills) | 1.0.0 | Find duplicate or overlapping skills and disable the extras |
| [skill-flow](./skill-flow) | 1.0.0 | Audit a skill family's flow for broken handoffs and dead ends, without editing it |
| [improve-skills](./improve-skills) | 1.1.0 | Apply one lesson to one skill, after your confirmation |
| [agents-md-improver](./agents-md-improver) | 1.0.0 | Audit and improve `AGENTS.md` (shared by Claude, Codex, Gemini, …) |

manage-context's report opens on **Where the baseline goes**: the tokens every session pays before you type anything.

![manage-context report, Baseline tab: a treemap of a session's ~37k starting tokens by category (built-in tools, skills, MCP servers, system prompt), with summary cards above and module tabs on the left](./docs/manage-context-baseline.png)

## Writing & code

| Skill | Version | Description |
|-------|---------|-------------|
| [humanizer](./humanizer) | 2.8.1 | Remove signs of AI-generated writing. Based on [blader/humanizer](https://github.com/blader/humanizer) |
| [simplify-python](./simplify-python) | 1.0.0 | Make recent Python cleaner without changing behavior |
| [pr-report](./pr-report) | 1.0.1 | PR health dashboard: who each open PR is waiting on, cycle and pickup time, review coverage, size and risk, and /pr + /pr-classify adoption. Markdown in chat, `--html` for a full page. `/pr-report [owner/repo]` |
| [log-progress](./log-progress) | 1.0.0 | Keep a living log of what was established, tested and rejected (with reasons), as one Linear comment edited in place or a markdown file, so the next agent can start a different experiment without re-running dead ends. `/log-progress [ISSUE-ID|path.md]` |
| [slack-comm](./slack-comm) | 5.0.0 | Turn the session's work into a Slack draft; picks the format itself: reply, request, status, PR post, or incident report. `/slack-comm` |

## Utilities

| Skill | Version | Description |
|-------|---------|-------------|
| [excalidraw-diagram](./excalidraw-diagram) | 1.0.0 | Create Excalidraw diagrams. Based on [coleam00/excalidraw-diagram-skill](https://github.com/coleam00/excalidraw-diagram-skill) |
| [loom-transcript](./loom-transcript) | 1.0.0 | Fetch and summarize a public Loom video's transcript. `/loom-transcript <url>` |
| [local-artifact](./local-artifact) | 1.0.0 | Build HTML pages into a local gallery instead of using the built-in `Artifact` tool. `/local-artifact` |

## Install

```bash
npx skills add ccomkhj/skills --full-depth   # --full-depth includes the plugin-bundled skills
```

**As Claude Code plugins** (inside Claude Code):

```
/plugin marketplace add ccomkhj/skills
/plugin install long-haul@ccomkhj-skills
/plugin install dual-haul@ccomkhj-skills
/plugin install product-bridge@ccomkhj-skills
/plugin install night-shift@ccomkhj-skills
```

**Manually:** clone and run [`sync.sh`](./sync.sh). It symlinks every skill into `~/.claude/skills` and `~/.agents/skills`, and never overwrites real files. It also removes links to skills this repo no longer has; `--dry-run` shows the changes first. To leave a skill out, add its name to `.sync-skip` at the repo root.

```bash
git clone git@github.com:ccomkhj/skills.git
./skills/sync.sh
```
