# Agent guidelines

## Commits

- **Do not add a `Co-Authored-By: Claude …` trailer** (or any AI co-author line)
  to commit messages or PR bodies in this repo. Commits are authored by the repo
  owner only.

## Versions

- `plugin.json`'s version bumps itself on `main` when a shipped skill changed (`scripts/bump-plugin-version.sh`),
  so leave it alone. Edit it by hand only for a minor or major release.

## Writing skills

Agents are smart: say WHY and the core idea, not every case. This covers `references/` too.
Templates and lookup material go in `references/` or `scripts/`, not `SKILL.md`.
When editing, change the existing sentence before adding one. If an agent would get it right without the line, cut it.
