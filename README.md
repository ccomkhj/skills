# Skills

My personal [Agent Skills](https://docs.claude.com/en/docs/claude-code/skills) for Claude Code (most also work in Codex, Gemini CLI, …).

Nine stable skills, shipped as one Claude Code plugin, **`hj-skills`**: review a PR, get a second opinion, share the result, and keep your skills and context in shape.

## Engineering

Someone else checks the agent's work: before you build, on the pull request, and after the review. Click the GIF to watch its 80-second video, with sound.

<a href="https://github.com/user-attachments/assets/f6554bf3-d1d3-4908-8f92-afb137ea2041"><img src="./docs/demos/engineering.gif" alt="pr-review: 933 tests passed, and a fresh session still found a secret that should be blurred, visible in 120 of 300 video frames" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [pair-consult](./skills/engineering/pair-consult) | 2.0.0 | Second opinion from the other CLI: you propose, a headless Codex/Claude reviewer critiques it cold (review → respond → re-review), then you decide |
| [sub-consult](./skills/engineering/sub-consult) | 2.0.0 | Faster pair-consult: a panel of reviewers (defined in `panel.toml`) runs in parallel |
| [triage-review](./skills/engineering/triage-review) | 1.0.0 | Sort review feedback (PR threads, a pasted review, your own fix list) into Fix / Skip / Decide, each with evidence; on "go", fix, push and reply on each thread. `/hj-skills:triage-review [PR]` |
| [pr-review](./skills/engineering/pr-review) | 2.5.0 | A fresh headless session builds a PR's ledger on its exact head: reproduces the author's evidence, adds the risks it missed, checks spec and written rules, adds the expert reviewers the diff calls for, raises only verified issues. One PR comment, inline findings, and a `verdict.json`; then the pr-classify gate decides. Started by the job driver or by a hook on `gh pr create`. The session never merges |
| [pr-classify](./skills/engineering/pr-classify) | 2.3.0 | Two classes: auto-merge or review required. A deterministic gate checks the reviewer's ledger, repo policy (read from the base branch), protected paths, size and checks; merges pinned to the head only where the repo opts in. Reuses pr-review's ledger. `/hj-skills:pr-classify [PR]` |

```
/hj-skills:pair-consult [what the reviewer should judge, or a new question] [--number 7] [--effort high|xhigh]
/hj-skills:sub-consult  "<question>" [--number 3]
```

## Productivity

| Skill | Version | Description |
|-------|---------|-------------|
| [slack-comm](./skills/productivity/slack-comm) | 5.0.0 | Turn the session's work into a Slack draft; picks the format itself: reply, request, status, PR post, or incident report. `/hj-skills:slack-comm` |
| [local-artifact](./skills/productivity/local-artifact) | 1.0.0 | Build HTML pages into a local gallery instead of using the built-in `Artifact` tool. `/hj-skills:local-artifact` |

## Agent setup

Keep your skills and context in shape. Click the GIF to watch its one-minute video, with sound.

<a href="https://github.com/user-attachments/assets/99170dc1-c5d3-4e49-88ac-052c0eef2ad4"><img src="./docs/demos/hygiene.gif" alt="manage-context: 37,273 tokens before you type, split by category, and the 68% you can change" width="640"></a>

| Skill | Version | Description |
|-------|---------|-------------|
| [manage-context](./skills/agent-setup/manage-context) | 1.4.0 | See what fills your context window, switch each skill, plugin, MCP server or tool on or off, and remove redundant skill installs. `/hj-skills:manage-context` |
| [improve-skills](./skills/agent-setup/improve-skills) | 1.2.0 | Apply one lesson to one skill, after your confirmation; then old and new redo the same tasks and a blind judge says whether the edit helped. `/hj-skills:improve-skills` |

manage-context's report opens on **Where the baseline goes**: the tokens every session pays before you type anything.

![manage-context report, Baseline tab: a treemap of a session's ~37k starting tokens by category (built-in tools, skills, MCP servers, system prompt), with summary cards above and module tabs on the left](./docs/manage-context-baseline.png)

## Install

**As a Claude Code plugin** (installs the 9 `hj-skills` skills under `/hj-skills:<skill>`):

```
/plugin marketplace add ccomkhj/skills
/plugin install hj-skills@ccomkhj-skills
```

**With `npx skills`** (offers every skill, including the ones in progress):

```bash
npx skills add ccomkhj/skills
```

**Manually (all skills, including `in-progress`):** clone and run [`sync.sh`](./sync.sh). It symlinks every skill into `~/.claude/skills` and `~/.agents/skills`, and never overwrites real files. It also removes links to skills this repo no longer has; `--dry-run` shows the changes first. To leave a skill out, add its name to `.sync-skip` at the repo root.

```bash
git clone git@github.com:ccomkhj/skills.git
./skills/sync.sh
```

## More

- [In progress](./skills/in-progress/README.md): skills still changing, plus the retired ones.
- [How night-shift works](./docs/night-shift/README.md): where `pr-review` and `pr-classify` fit in an overnight job.
