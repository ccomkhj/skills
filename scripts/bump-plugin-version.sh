#!/usr/bin/env bash
# Bump the patch version in plugin.json if anything the plugin ships changed since the version last did.
# Claude Code keeps users on their cached copy until that string changes, so a forgotten bump hides every fix.
# .github/workflows/plugin-version.yml runs this on main; a minor or major bump is still made by hand.
#
# Pre:  a full clone (the last bump is found in the history), HEAD checked out.
# Post: plugin.json is edited but not committed, or left alone when nothing shipped changed. Prints which.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
manifest=.claude-plugin/plugin.json

[[ $(git rev-parse --is-shallow-repository) == false ]] || { echo "needs the full history, this clone is shallow" >&2; exit 1; }
version=$(jq -er .version "$manifest")
[[ $version =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || { echo "not x.y.z: $version" >&2; exit 1; }
next=${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.$((BASH_REMATCH[3] + 1))

last=$(git log --topo-order -1 --format=%H -G'"version":' -- "$manifest")
[[ -n $last ]] || { echo "no commit sets a version in $manifest" >&2; exit 1; }
shipped=("$manifest" hooks)
while IFS= read -r skill; do shipped+=("$skill"); done < <(jq -r '.skills[]' "$manifest")

if git diff --quiet "$last" HEAD -- "${shipped[@]}"; then echo "unchanged: $version"; exit 0; fi
edited=$(jq --arg v "$next" '.version = $v' "$manifest")
printf '%s\n' "$edited" > "$manifest"
echo "bumped: $version -> $next"
