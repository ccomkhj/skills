# Skills

My personal [Agent Skills](https://docs.claude.com/en/docs/claude-code/skills) for Claude Code (most also work in Codex, Gemini CLI, …).

Seven stable skills, shipped as one Claude Code plugin, **`hj-skills`**: review a PR, get a second opinion, and share the result.

## Engineering

| Skill | Version | Description |
|-------|---------|-------------|
| [pair-consult](./skills/engineering/pair-consult) | 2.0.0 | Second opinion from the other CLI: you propose, a headless Codex/Claude reviewer critiques it cold (review → respond → re-review), then you decide |
| [sub-consult](./skills/engineering/sub-consult) | 2.0.0 | Faster pair-consult: a panel of reviewers (defined in `panel.toml`) runs in parallel |
| [triage-review](./skills/engineering/triage-review) | 1.0.0 | Sort review feedback (PR threads, a pasted review, your own fix list) into Fix / Skip / Decide, each with evidence; on "go", fix, push and reply on each thread. `/hj-skills:triage-review [PR]` |
| [pr-review](./skills/engineering/pr-review) | 2.4.0 | A fresh headless session builds a PR's ledger on its exact head: reproduces the author's evidence, adds the risks it missed, checks spec and written rules, adds the expert reviewers the diff calls for, raises only verified issues. One PR comment, inline findings, and a `verdict.json`; then the pr-classify gate decides. Started by the job driver or by a hook on `gh pr create`. The session never merges |
| [pr-classify](./skills/engineering/pr-classify) | 2.2.0 | Two classes: auto-merge or review required. A deterministic gate checks the reviewer's ledger, repo policy (read from the base branch), protected paths, size and checks; merges pinned to the head only where the repo opts in. Reuses pr-review's ledger. `/hj-skills:pr-classify [PR]` |

```
/hj-skills:pair-consult [what the reviewer should judge, or a new question] [--number 7] [--effort high|xhigh]
/hj-skills:sub-consult  "<question>" [--number 3]
```

## Productivity

| Skill | Version | Description |
|-------|---------|-------------|
| [slack-comm](./skills/productivity/slack-comm) | 5.0.0 | Turn the session's work into a Slack draft; picks the format itself: reply, request, status, PR post, or incident report. `/hj-skills:slack-comm` |
| [local-artifact](./skills/productivity/local-artifact) | 1.0.0 | Build HTML pages into a local gallery instead of using the built-in `Artifact` tool. `/hj-skills:local-artifact` |

## Install

**As a Claude Code plugin** (installs the 7 `hj-skills` skills under `/hj-skills:<skill>`):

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
