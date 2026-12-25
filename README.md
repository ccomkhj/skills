# Skills

My personal [Agent Skills](https://docs.claude.com/en/docs/claude-code/skills) for Claude Code (most also work in Codex, Gemini CLI, …).

The repository ships one Claude Code plugin, **`hj-skills`**, defined in [`.claude-plugin/plugin.json`](./.claude-plugin/plugin.json). Each skill is a folder with a `SKILL.md` (what the agent reads) plus optional `references/`, `scripts/` and `agents/`:

- **Plugin (`hj-skills`)**: stable skills under `skills/<category>/<skill>` (invoked as `/hj-skills:<skill>`).
- **In progress**: everything else under `skills/in-progress/<category>/<skill>`.

Workflow groupings (`night-shift`, `long-haul`, `product-bridge`) are documented under [`docs/`](./docs/) rather than nested plugin directories. Shared night-shift tests live in [`tests/night-shift/`](./tests/night-shift/).

Click a GIF to watch its one-minute video, with sound.

## Plugin (`hj-skills`)

Installed with `/plugin install hj-skills@ccomkhj-skills`, exposing seven skills under the `/hj-skills:` namespace (e.g. `/hj-skills:pr-review`).

### Engineering

| Skill | Version | Description |
|-------|---------|-------------|
| [pair-consult](./skills/engineering/pair-consult) | 2.0.0 | Second opinion from the other CLI: you propose, a headless Codex/Claude reviewer critiques it cold (review → respond → re-review), then you decide |
| [sub-consult](./skills/engineering/sub-consult) | 2.0.0 | Faster pair-consult: a panel of reviewers (defined in `panel.toml`) runs in parallel |
| [triage-review](./skills/engineering/triage-review) | 1.0.0 | Sort review feedback (PR threads, a pasted review, your own fix list) into Fix / Skip / Decide, each with evidence; on "go", fix, push and reply on each thread. `/hj-skills:triage-review [PR]` |
| [pr-review](./skills/engineering/pr-review) | 2.4.0 | A fresh headless session builds a PR's ledger on its exact head: reproduces the author's evidence, adds the risks it missed, checks spec and written rules, adds the expert reviewers the diff calls for, raises only verified issues. One PR comment, inline findings, and a `verdict.json`; then the pr-classify gate decides. Started by the job driver or by a hook on `gh pr create`. The session never merges |
| [pr-classify](./skills/engineering/pr-classify) | 2.2.0 | Two classes: auto-merge or review required. A deterministic gate checks the reviewer's ledger, repo policy (read from the base branch), protected paths, size and checks; merges pinned to the head only where the repo opts in. Reuses pr-review's ledger. `/hj-skills:pr-classify [PR]` |

### Productivity

| Skill | Version | Description |
|-------|---------|-------------|
| [slack-comm](./skills/productivity/slack-comm) | 5.0.0 | Turn the session's work into a Slack draft; picks the format itself: reply, request, status, PR post, or incident report. `/hj-skills:slack-comm` |
| [local-artifact](./skills/productivity/local-artifact) | 1.0.0 | Build HTML pages into a local gallery instead of using the built-in `Artifact` tool. `/hj-skills:local-artifact` |

```
/hj-skills:pair-consult [what the reviewer should judge, or a new question] [--number 7] [--effort high|xhigh]
/hj-skills:sub-consult  "<question>" [--number 3]
```

## In progress

Not part of the `hj-skills` plugin; kept under `skills/in-progress/<category>/<skill>`.

### Engineering

<a href="https://github.com/user-attachments/assets/60e8d347-97ac-41fa-82bb-eaa5f801a00d"><img src="./docs/demos/loops.gif" alt="long-haul: every try is measured against the best so far; after two misses in a row it goes back to the original code with a new idea" width="49%"></a> <a href="https://github.com/user-attachments/assets/9687dd91-0055-429c-9b5e-748a0a6c3051"><img src="./docs/demos/database.gif" alt="to-dbml: a draft that points to a table that does not exist is refused, and nothing is saved" width="49%"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [simplify-python](./skills/in-progress/engineering/simplify-python) | 1.0.0 | Make recent Python cleaner without changing behavior |
| [to-dbml](./skills/in-progress/engineering/to-dbml) | 1.0.0 | Turn ORM models, migrations, SQL or a live DB into a validated [DBML](https://dbml.dbdiagram.io/docs) snapshot, with version history and migration diffs. `/to-dbml` |
| [pr-report](./skills/in-progress/engineering/pr-report) | 1.0.1 | PR health dashboard: who each open PR is waiting on, cycle and pickup time, review coverage, size and risk, and /pr + /pr-classify adoption. Markdown in chat, `--html` for a full page. `/pr-report [owner/repo]` |
| [log-progress](./skills/in-progress/engineering/log-progress) | 1.0.0 | Keep a living log of what was established, tested and rejected (with reasons), as one Linear comment edited in place or a markdown file, so the next agent can start a different experiment without re-running dead ends. `/log-progress [ISSUE-ID|path.md]` |

#### night-shift workflow — overnight job to reviewed PR

Submit a job in the evening; by morning one PR exists, built unattended by pstack, proven against the job's own check, with an independent review. A two-class gate merges it only if every claim was reproduced and the repo opted in. [How it works, with a diagram](./docs/night-shift/README.md).

`pr-review` and `pr-classify` are in the `hj-skills` plugin above; `night-submit` lives here in `in-progress`.

| Skill | Version | Description |
|-------|---------|-------------|
| [night-submit](./skills/in-progress/engineering/night-submit) | 0.4.0 | Agree a fixed spec and an executable check, preflight them, and detach the overnight build, briefed to earn auto-merge with reproducible evidence. `/night-submit <repo>` |

#### long-haul workflow — solo goal loop

[Docs](./docs/long-haul/README.md).

| Skill | Description |
|-------|-------------|
| [long-haul](./skills/in-progress/engineering/long-haul) | Orchestrator: spec → `/goal` → loop in a git worktree, keeping only measured wins, until the goal holds |
| [haul-spec](./skills/in-progress/engineering/haul-spec) | 1. Turn the ask into a verifiable spec (`.longhaul/SPEC.md`) |
| [haul-goal](./skills/in-progress/engineering/haul-goal) | 2. Turn the spec into a `/goal` completion condition |
| [haul-loop](./skills/in-progress/engineering/haul-loop) | 3. Per-turn explore/exploit loop; `--background` runs overnight |
| [haul-ship](./skills/in-progress/engineering/haul-ship) | 4. Report goal vs. achieved, commit, open a PR |

### Product design

#### product-bridge workflow — problem to developer handoff

Five stages for a PM working on an existing Next.js/React app. Each runs alone; together they share one record in `.productbridge/<ID>/`. [Docs](./docs/product-bridge/README.md).

<a href="https://github.com/user-attachments/assets/51ac111c-10b4-46dc-a089-ff08b5f9c482"><img src="./docs/demos/product-design.gif" alt="product-bridge: a direction can be approved by you and still not be tested with a customer" width="640"></a>

| Skill | Description |
|-------|-------------|
| [pb-define-problem](./skills/in-progress/product-design/pb-define-problem) | 1. Problem brief: observations, hypotheses and assumptions kept apart |
| [pb-explore-wireframes](./skills/in-progress/product-design/pb-explore-wireframes) | 2. 2–3 different flows for the same task (Figma if available) |
| [pb-validate-direction](./skills/in-progress/product-design/pb-validate-direction) | 3. Research plan or evidence matrix, plus your decision |
| [pb-build-prototype](./skills/in-progress/product-design/pb-build-prototype) | 4. Prototype on a `pb/` branch in the real app |
| [pb-developer-handoff](./skills/in-progress/product-design/pb-developer-handoff) | 5. Behavior spec, acceptance criteria, issue draft |

### Productivity

<a href="https://github.com/user-attachments/assets/6ae7fc0a-6fab-4a25-beda-51be92ec8f36"><img src="./docs/demos/writing.gif" alt="humanizer: marks the phrases that only sound good, then rewrites 40 words as 21" width="49%"></a> <a href="https://github.com/user-attachments/assets/134bfcfe-3f39-4cbb-95ee-b62654480e7b"><img src="./docs/demos/utilities.gif" alt="excalidraw-diagram: writes the drawing as data, renders it, looks at it and fixes what overlaps" width="49%"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [humanizer](./skills/in-progress/productivity/humanizer) | 2.8.1 | Remove signs of AI-generated writing. Based on [blader/humanizer](https://github.com/blader/humanizer) |
| [excalidraw-diagram](./skills/in-progress/productivity/excalidraw-diagram) | 1.0.0 | Create Excalidraw diagrams. Based on [coleam00/excalidraw-diagram-skill](https://github.com/coleam00/excalidraw-diagram-skill) |
| [loom-transcript](./skills/in-progress/productivity/loom-transcript) | 1.0.0 | Fetch and summarize a public Loom video's transcript. `/loom-transcript <url>` |

### Learning & thinking

Understand a system or a concept, or question an idea before acting on it.

<a href="https://github.com/user-attachments/assets/2e2f5695-c31b-4367-a156-970a0442cd69"><img src="./docs/demos/framing.gif" alt="deassemble: the manual says every skill is linked; the run shows 60 links and 5 skills left out" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [ai-tutorial](./skills/in-progress/learning/ai-tutorial) | 1.6.0 | Teach an AI/ML concept or connected system as an interactive HTML lesson or walkthrough. `/ai-tutorial <concept>` |
| [step-by-step](./skills/in-progress/learning/step-by-step) | 1.1.0 | Explain a codebase or process as groups of blocks, each with a technical and a plain-language explanation |
| [deassemble](./skills/in-progress/learning/deassemble) | 1.3.0 | Like step-by-step, but actually runs the code and builds an interactive report from what it observed |
| [first-principles](./skills/in-progress/learning/first-principles) | 1.0.0 | Clarify a problem before planning, one source-checked question at a time |
| [socrates](./skills/in-progress/learning/socrates) | 1.0.0 | Find a recurring belief in your past prompts and question it Socratically. `/socrates` |

### Agent setup

Keep skills, context and `AGENTS.md` in shape.

<a href="https://github.com/user-attachments/assets/99170dc1-c5d3-4e49-88ac-052c0eef2ad4"><img src="./docs/demos/hygiene.gif" alt="manage-context: 37,273 tokens before you type, split by category, and the 68% you can change" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [manage-context](./skills/in-progress/agent-setup/manage-context) | 1.4.0 | See what fills your context window, switch each skill, plugin, MCP server or tool on or off, and remove redundant skill installs. `/manage-context` |
| [scan-sessions-and-learn](./skills/in-progress/agent-setup/scan-sessions-and-learn) | 1.7.1 | Review recent sessions for recurring workflows and friction, and route each lesson to the right fix |
| [skill-flow](./skills/in-progress/agent-setup/skill-flow) | 1.0.0 | Audit a skill family's flow for broken handoffs and dead ends, without editing it |
| [improve-skills](./skills/in-progress/agent-setup/improve-skills) | 1.2.0 | Apply one lesson to one skill, after your confirmation; then old and new redo the same tasks and a blind judge says whether the edit helped |
| [agents-md-improver](./skills/in-progress/agent-setup/agents-md-improver) | 1.0.0 | Audit and improve `AGENTS.md` (shared by Claude, Codex, Gemini, …) |

manage-context's report opens on **Where the baseline goes**: the tokens every session pays before you type anything.

![manage-context report, Baseline tab: a treemap of a session's ~37k starting tokens by category (built-in tools, skills, MCP servers, system prompt), with summary cards above and module tabs on the left](./docs/manage-context-baseline.png)

## Retired

Deleted because I stopped using them, not because something replaced them. The source stays at the tag [`retired/2026-12-25`](https://github.com/ccomkhj/skills/tree/retired/2026-12-25).

| Skill | What it did |
|-------|-------------|
| [dual-haul](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/dual-haul) (plugin, 6 skills) | Raced Claude against Codex round by round and merged the measured winner |
| [pair-optimize](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/pair-optimize), [pair-ratchet](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/pair-ratchet) | Sped up a query or Python path with a second agent checking each win; ratchet repeated it on the next bottleneck |
| [find-overlapping-skills](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/find-overlapping-skills) | Grouped installed skills that do the same job and disabled the extras |
| [organize-skill-mcp](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/organize-skill-mcp) | Scanned skill and MCP configs across Claude, Cursor, Windsurf, Codex and Gemini |

## Install

**As a Claude Code plugin** (installs the 7 `hj-skills` skills under `/hj-skills:<skill>`):

```
/plugin marketplace add ccomkhj/skills
/plugin install hj-skills@ccomkhj-skills
```

**With `npx skills`:**

```bash
npx skills add ccomkhj/skills
```

**Manually (all skills, including `in-progress`):** clone and run [`sync.sh`](./sync.sh). It symlinks every skill into `~/.claude/skills` and `~/.agents/skills`, and never overwrites real files. It also removes links to skills this repo no longer has; `--dry-run` shows the changes first. To leave a skill out, add its name to `.sync-skip` at the repo root.

```bash
git clone git@github.com:ccomkhj/skills.git
./skills/sync.sh
```
