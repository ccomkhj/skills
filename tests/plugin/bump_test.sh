#!/usr/bin/env bash
# Runs bump-plugin-version.sh in throwaway repos and checks when it bumps.
#
#   tests/plugin/bump_test.sh
set -uo pipefail

script=$(cd "$(dirname "$0")/../../scripts" && pwd)/bump-plugin-version.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@localhost GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@localhost
fails=0
expect() { # $1=name, $2=wanted version
  local out got; out=$("$script" 2>&1); got=$(jq -r .version .claude-plugin/plugin.json)
  if [[ $got == "$2" ]]; then echo "PASS  $1"; else echo "FAIL  $1: want $2, got $got ($out)"; fails=$((fails + 1)); fi
}
save() { git add -A; git -c commit.gpgsign=false commit -qm "$1"; }
fresh() {
  cd "$T" && rm -rf repo && git init -q -b main repo && cd repo && mkdir -p .claude-plugin skills/a skills/draft
  printf '{\n  "version": "1.1.0",\n  "skills": [\n    "./skills/a"\n  ]\n}\n' > .claude-plugin/plugin.json
  echo one > skills/a/SKILL.md; echo one > skills/draft/SKILL.md; save start
}

fresh; expect "nothing changed since the version was set" 1.1.0
echo two > skills/draft/SKILL.md; save draft; expect "a skill the plugin does not ship changed" 1.1.0
echo two > skills/a/SKILL.md; save a; expect "a shipped skill changed" 1.1.1
save bump; expect "the bump itself does not cause another" 1.1.1
echo three > skills/a/SKILL.md; save a; echo four > skills/a/SKILL.md; save a; expect "several changes get one bump" 1.1.2

fresh; mkdir hooks; echo '{}' > hooks/hooks.json; save hook; expect "a shipped hook changed" 1.1.1
fresh; jq '.skills += ["./skills/draft"]' .claude-plugin/plugin.json > new && mv new .claude-plugin/plugin.json; save ship
expect "a skill was added to the plugin" 1.1.1
fresh; echo two > skills/a/SKILL.md; jq '.version = "2.0.0"' .claude-plugin/plugin.json > new && mv new .claude-plugin/plugin.json; save major
expect "a bump made by hand is kept" 2.0.0

fresh; git switch -qc pr; echo two > skills/a/SKILL.md; save pr; git switch -q main
echo two > skills/draft/SKILL.md; jq '.version = "1.2.0"' .claude-plugin/plugin.json > new && mv new .claude-plugin/plugin.json; save minor
git -c commit.gpgsign=false merge -q --no-edit pr; expect "a PR started before the last bump and merged after it" 1.2.1

fresh; git switch -qc pr; jq '.version = "1.2.0"' .claude-plugin/plugin.json > new && mv new .claude-plugin/plugin.json; save minor
echo two > skills/a/SKILL.md; save a; git switch -q main; git -c commit.gpgsign=false merge -q --no-ff --no-edit pr
expect "a bump made by hand inside a PR, before its last skill commit" 1.2.0

fresh; echo '{"owner": {"name": "Owner", "email": "owner@localhost"}}' > .claude-plugin/marketplace.json
echo two > skills/a/SKILL.md; git add -A; git -c commit.gpgsign=false commit -qm a --author "Claude <c@localhost>"; "$script" --commit >/dev/null
got=$(git log -1 --format='%an %ae %cn %s'); want="Owner owner@localhost Owner Plugin 1.1.1"
if [[ $got == "$want" && -z $(git status --porcelain) ]]; then echo "PASS  the bump is committed as the owner"; else echo "FAIL  the bump is committed as the owner: $got"; fails=$((fails + 1)); fi

fresh; echo two > skills/a/SKILL.md; save a; git clone -q --depth 1 "file://$T/repo" "$T/shallow"; cd "$T/shallow"
if "$script" >/dev/null 2>&1; then echo "FAIL  a shallow clone is refused"; fails=$((fails + 1)); else echo "PASS  a shallow clone is refused"; fi

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
