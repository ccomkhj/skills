#!/usr/bin/env bash
# Feeds on-pr-created.sh the JSON Claude Code sends and checks which PR, if any, it starts a review for.
#
#   tests/night-shift/hook_test.sh
set -uo pipefail

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export T PR_REVIEW_HOME=$T/reviews
unset PR_REVIEW_HOOK_OFF
# The hook starts the run.sh next to it, so a copy of it beside a stub is the whole seam.
cp "$(dirname "$0")/../../skills/engineering/pr-review/scripts/on-pr-created.sh" "$T/"
printf '#!/usr/bin/env bash\necho "$1" > "$T/started"\n' > "$T/run.sh"; chmod +x "$T/run.sh"
PR=https://github.com/o/r/pull/7
# GitHub's answer is $T/github, put through the hook's own filter; without that file gh fails.
mkdir "$T/bin"; printf '#!/usr/bin/env bash\nwhile [[ $1 != -q ]]; do shift; done\njq -r "$2" "$T/github"\n' > "$T/bin/gh"; chmod +x "$T/bin/gh"
export PATH=$T/bin:$PATH
github() { jq -n --argjson mine "$1" --argjson age "$2" '{data: {resource: {viewerDidAuthor: $mine, createdAt: (now - $age | floor | todate)}}}' > "$T/github"; }
github true 5

ok() { jq -n --arg c "$1" --arg o "$2" '{hook_event_name: "PostToolUse", tool_input: {command: $c}, tool_response: {stdout: $o}}'; }
failed() { jq -n --arg c "$1" --arg e "$2" '{hook_event_name: "PostToolUseFailure", tool_input: {command: $c}, error: $e}'; }
hook() { rm -f "$T/started"; "$T/on-pr-created.sh" > "$T/out"; }
started() { local i; for ((i = 0; i < 50; i++)); do [[ -s $T/started ]] && break; sleep 0.1; done; [[ $(cat "$T/started" 2>/dev/null) == "$PR" ]]; }
refused() { sleep 0.3; [[ ! -e $T/started ]] && grep -q "$1" "$T/out"; }
silent() { sleep 0.3; [[ ! -e $T/started && ! -s $T/out ]]; }
fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; sed 's/^/      /' "$T/out"; fails=$((fails + 1)); fi; }

ok "gh pr create --fill" "$PR" | hook
expect "a created PR is reviewed" started
failed "gh pr create --fill; sleep 45; gh pr checks" $'Exit code 8\nremote: https://github.com/o/r/pull/new/b\n'"$PR"$'\ntest\tpending\t0\thttps://github.com/o/r/actions/runs/1/job/2' | hook
expect "so is one whose command failed on a later step" started
failed "gh pr create --fill" $'Exit code 1\na pull request for branch "b" into branch "main" already exists:\n'"$PR" | hook
expect "a PR that already existed is left alone" silent
failed "gh pr create --fill" $'Exit code 1\npull request create failed: No commits between main and b' | hook
expect "a create that made no PR is silent" silent
ok "gh pr view 7" "$PR" | hook
expect "another command is ignored" silent
ok "gh pr create --fill; gh pr view 8" "$PR"$'\nhttps://github.com/o/r/pull/8' | hook
expect "two PR URLs start nothing and say so" grep -q "found 2 PR URLs" "$T/out"

github false 5
ok 'grep -rn "gh pr create" untrusted' "README: try gh pr create, for example $PR" | hook
expect "someone else's PR, named in a file, is not reviewed" refused "didn't just open"
github true 86400
ok "gh pr create --help; cat notes" "$PR" | hook
expect "nor is an old PR of the user's" refused "didn't just open"
echo '{"data": {"resource": null}}' > "$T/github"
ok "gh pr create --fill" "$PR" | hook
expect "nor one GitHub doesn't know" refused "no review started"
rm "$T/github"
ok "gh pr create --fill" "$PR" | hook
expect "when GitHub can't be asked, nothing starts and it says so" refused "could not ask GitHub"

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
