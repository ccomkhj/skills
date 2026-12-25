#!/usr/bin/env bash
# Feeds on-pr-created.sh the JSON Claude Code sends and checks which PR, if any, it starts a review for.
#
#   skills/engineering/night-shift/tests/hook_test.sh
set -uo pipefail

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export T PR_REVIEW_HOME=$T/reviews
unset PR_REVIEW_HOOK_OFF
# The hook starts the run.sh next to it, so a copy of it beside a stub is the whole seam.
cp "$(dirname "$0")/../skills/pr-review/scripts/on-pr-created.sh" "$T/"
printf '#!/usr/bin/env bash\necho "$1" > "$T/started"\n' > "$T/run.sh"; chmod +x "$T/run.sh"
PR=https://github.com/o/r/pull/7

ok() { jq -n --arg c "$1" --arg o "$2" '{hook_event_name: "PostToolUse", tool_input: {command: $c}, tool_response: {stdout: $o}}'; }
failed() { jq -n --arg c "$1" --arg e "$2" '{hook_event_name: "PostToolUseFailure", tool_input: {command: $c}, error: $e}'; }
hook() { rm -f "$T/started"; "$T/on-pr-created.sh" > "$T/out"; }
started() { local i; for ((i = 0; i < 50; i++)); do [[ -s $T/started ]] && break; sleep 0.1; done; [[ $(cat "$T/started" 2>/dev/null) == "$PR" ]]; }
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

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
