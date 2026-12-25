# In progress

Skills I still change often. They are not part of the [`hj-skills` plugin](../../README.md); [`sync.sh`](../../sync.sh) and `npx skills` install them.

Click a GIF to watch its one-minute video, with sound.

## Engineering

<a href="https://github.com/user-attachments/assets/60e8d347-97ac-41fa-82bb-eaa5f801a00d"><img src="../../docs/demos/loops.gif" alt="long-haul: every try is measured against the best so far; after two misses in a row it goes back to the original code with a new idea" width="49%"></a> <a href="https://github.com/user-attachments/assets/9687dd91-0055-429c-9b5e-748a0a6c3051"><img src="../../docs/demos/database.gif" alt="to-dbml: a draft that points to a table that does not exist is refused, and nothing is saved" width="49%"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [simplify-python](./engineering/simplify-python) | 1.0.0 | Make recent Python cleaner without changing behavior |
| [to-dbml](./engineering/to-dbml) | 1.0.0 | Turn ORM models, migrations, SQL or a live DB into a validated [DBML](https://dbml.dbdiagram.io/docs) snapshot, with version history and migration diffs. `/to-dbml` |
| [pr-report](./engineering/pr-report) | 1.0.1 | PR health dashboard: who each open PR is waiting on, cycle and pickup time, review coverage, size and risk, and /pr + /pr-classify adoption. Markdown in chat, `--html` for a full page. `/pr-report [owner/repo]` |
| [log-progress](./engineering/log-progress) | 1.0.0 | Keep a living log of what was established, tested and rejected (with reasons), as one Linear comment edited in place or a markdown file, so the next agent can start a different experiment without re-running dead ends. `/log-progress [ISSUE-ID|path.md]` |

### night-shift workflow — overnight job to reviewed PR

Submit a job in the evening; by morning one PR exists, built unattended by pstack, proven against the job's own check, with an independent review. A two-class gate merges it only if every claim was reproduced and the repo opted in. [How it works, with a diagram](../../docs/night-shift/README.md).

`pr-review` and `pr-classify` are in the `hj-skills` plugin; `night-submit` lives here.

| Skill | Version | Description |
|-------|---------|-------------|
| [night-submit](./engineering/night-submit) | 0.4.0 | Agree a fixed spec and an executable check, preflight them, and detach the overnight build, briefed to earn auto-merge with reproducible evidence. `/night-submit <repo>` |

### long-haul workflow — solo goal loop

[Docs](../../docs/long-haul/README.md).

| Skill | Description |
|-------|-------------|
| [long-haul](./engineering/long-haul) | Orchestrator: spec → `/goal` → loop in a git worktree, keeping only measured wins, until the goal holds |
| [haul-spec](./engineering/haul-spec) | 1. Turn the ask into a verifiable spec (`.longhaul/SPEC.md`) |
| [haul-goal](./engineering/haul-goal) | 2. Turn the spec into a `/goal` completion condition |
| [haul-loop](./engineering/haul-loop) | 3. Per-turn explore/exploit loop; `--background` runs overnight |
| [haul-ship](./engineering/haul-ship) | 4. Report goal vs. achieved, commit, open a PR |

## Product design

### product-bridge workflow — problem to developer handoff

Five stages for a PM working on an existing Next.js/React app. Each runs alone; together they share one record in `.productbridge/<ID>/`. [Docs](../../docs/product-bridge/README.md).

<a href="https://github.com/user-attachments/assets/51ac111c-10b4-46dc-a089-ff08b5f9c482"><img src="../../docs/demos/product-design.gif" alt="product-bridge: a direction can be approved by you and still not be tested with a customer" width="640"></a>

| Skill | Description |
|-------|-------------|
| [pb-define-problem](./product-design/pb-define-problem) | 1. Problem brief: observations, hypotheses and assumptions kept apart |
| [pb-explore-wireframes](./product-design/pb-explore-wireframes) | 2. 2–3 different flows for the same task (Figma if available) |
| [pb-validate-direction](./product-design/pb-validate-direction) | 3. Research plan or evidence matrix, plus your decision |
| [pb-build-prototype](./product-design/pb-build-prototype) | 4. Prototype on a `pb/` branch in the real app |
| [pb-developer-handoff](./product-design/pb-developer-handoff) | 5. Behavior spec, acceptance criteria, issue draft |

## Productivity

<a href="https://github.com/user-attachments/assets/6ae7fc0a-6fab-4a25-beda-51be92ec8f36"><img src="../../docs/demos/writing.gif" alt="humanizer: marks the phrases that only sound good, then rewrites 40 words as 21" width="49%"></a> <a href="https://github.com/user-attachments/assets/134bfcfe-3f39-4cbb-95ee-b62654480e7b"><img src="../../docs/demos/utilities.gif" alt="excalidraw-diagram: writes the drawing as data, renders it, looks at it and fixes what overlaps" width="49%"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [humanizer](./productivity/humanizer) | 2.8.1 | Remove signs of AI-generated writing. Based on [blader/humanizer](https://github.com/blader/humanizer) |
| [excalidraw-diagram](./productivity/excalidraw-diagram) | 1.0.0 | Create Excalidraw diagrams. Based on [coleam00/excalidraw-diagram-skill](https://github.com/coleam00/excalidraw-diagram-skill) |
| [loom-transcript](./productivity/loom-transcript) | 1.0.0 | Fetch and summarize a public Loom video's transcript. `/loom-transcript <url>` |

## Learning & thinking

Understand a system or a concept, or question an idea before acting on it.

<a href="https://github.com/user-attachments/assets/2e2f5695-c31b-4367-a156-970a0442cd69"><img src="../../docs/demos/framing.gif" alt="deassemble: the manual says every skill is linked; the run shows 60 links and 5 skills left out" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [ai-tutorial](./learning/ai-tutorial) | 1.6.0 | Teach an AI/ML concept or connected system as an interactive HTML lesson or walkthrough. `/ai-tutorial <concept>` |
| [step-by-step](./learning/step-by-step) | 1.1.0 | Explain a codebase or process as groups of blocks, each with a technical and a plain-language explanation |
| [deassemble](./learning/deassemble) | 1.3.0 | Like step-by-step, but actually runs the code and builds an interactive report from what it observed |
| [first-principles](./learning/first-principles) | 1.0.0 | Clarify a problem before planning, one source-checked question at a time |
| [socrates](./learning/socrates) | 1.0.0 | Find a recurring belief in your past prompts and question it Socratically. `/socrates` |

## Agent setup

Keep skills, context and `AGENTS.md` in shape.

<a href="https://github.com/user-attachments/assets/99170dc1-c5d3-4e49-88ac-052c0eef2ad4"><img src="../../docs/demos/hygiene.gif" alt="manage-context: 37,273 tokens before you type, split by category, and the 68% you can change" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [manage-context](./agent-setup/manage-context) | 1.4.0 | See what fills your context window, switch each skill, plugin, MCP server or tool on or off, and remove redundant skill installs. `/manage-context` |
| [scan-sessions-and-learn](./agent-setup/scan-sessions-and-learn) | 1.7.1 | Review recent sessions for recurring workflows and friction, and route each lesson to the right fix |
| [skill-flow](./agent-setup/skill-flow) | 1.0.0 | Audit a skill family's flow for broken handoffs and dead ends, without editing it |
| [improve-skills](./agent-setup/improve-skills) | 1.2.0 | Apply one lesson to one skill, after your confirmation; then old and new redo the same tasks and a blind judge says whether the edit helped |
| [agents-md-improver](./agent-setup/agents-md-improver) | 1.0.0 | Audit and improve `AGENTS.md` (shared by Claude, Codex, Gemini, …) |

manage-context's report opens on **Where the baseline goes**: the tokens every session pays before you type anything.

![manage-context report, Baseline tab: a treemap of a session's ~37k starting tokens by category (built-in tools, skills, MCP servers, system prompt), with summary cards above and module tabs on the left](../../docs/manage-context-baseline.png)

## Retired

Deleted because I stopped using them, not because something replaced them. The source stays at the tag [`retired/2026-12-25`](https://github.com/ccomkhj/skills/tree/retired/2026-12-25).

| Skill | What it did |
|-------|-------------|
| [dual-haul](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/dual-haul) (plugin, 6 skills) | Raced Claude against Codex round by round and merged the measured winner |
| [pair-optimize](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/pair-optimize), [pair-ratchet](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/pair-ratchet) | Sped up a query or Python path with a second agent checking each win; ratchet repeated it on the next bottleneck |
| [find-overlapping-skills](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/find-overlapping-skills) | Grouped installed skills that do the same job and disabled the extras |
| [organize-skill-mcp](https://github.com/ccomkhj/skills/tree/retired/2026-12-25/organize-skill-mcp) | Scanned skill and MCP configs across Claude, Cursor, Windsurf, Codex and Gemini |
