#!/usr/bin/env bash
# PostToolUse and PostToolUseFailure hook: after `gh pr create` prints exactly one PR URL, and GitHub confirms that the user
# just opened that PR, start run.sh in the background.
# Both events, because the PR can exist although the command failed: `gh pr create …; gh pr checks` exits 8 while CI is pending.
# Never blocks or fails the author's session: every path exits 0; anything worth knowing goes to systemMessage.
#
# The hj-skills plugin brings this hook, off until PR_REVIEW_ON_CREATE is set (hooks/hooks.json).
# Install without the plugin (~/.claude/settings.json → the same entry in hooks.PostToolUse and hooks.PostToolUseFailure):
#   { "matcher": "Bash",
#     "hooks": [{ "type": "command", "timeout": 10,
#                 "command": "$HOME/.claude/skills/pr-review/scripts/on-pr-created.sh" }] }

# A driver that starts the review itself (night-shift) sets this, so a builder still pushing isn't reviewed early.
[[ -n ${PR_REVIEW_HOOK_OFF:-} ]] && exit 0

in=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$in")
[[ $cmd == *"gh pr create"* ]] || exit 0

say() { jq -n --arg m "pr-review: $1" '{systemMessage: $m}'; exit 0; }
run="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/run.sh"
log="${PR_REVIEW_HOME:-$HOME/.cache/pr-review}/launch.log"

# One unambiguous PR, or none: guessing which of several URLs was just created could review the wrong PR.
# A failed call has no stdout field: its output is the text in .error.
out=$(jq -r '[(.tool_response | if type == "object" then .stdout else . end), .error] | map(strings) | join("\n")' <<<"$in")
urls=$(grep -Eo 'https://[^[:space:]/]+/[^[:space:]/]+/[^[:space:]/]+/pull/[0-9]+' <<<"$out" | sort -u)
n=$(grep -c . <<<"$urls")
if [[ $(jq -r '.hook_event_name // ""' <<<"$in") == PostToolUseFailure ]]; then
  # Nothing was created: gh failed before a PR, or it named the one the branch already has.
  (( n > 0 )) && [[ $out != *"a pull request for branch"*"already exists"* ]] || exit 0
fi
(( n == 1 )) || say "found $n PR URLs in the output of \`gh pr create\`, so no review started. Start one by hand: $run <url>"

# Up to here it is only text: a grep over someone else's repo can hold both the command and a link. The review runs on the
# user's account, so GitHub has to say that they opened this PR, within what one Bash call can take.
host=${urls#https://}; host=${host%%/*}
mine=$(gh api graphql --hostname "$host" -f url="$urls" \
  -f query='query($url: URI!) { resource(url: $url) { ... on PullRequest { viewerDidAuthor createdAt } } }' \
  -q '.data.resource | (.viewerDidAuthor == true) and (now - (.createdAt | fromdateiso8601) < 900)' 2>/dev/null) \
  || say "could not ask GitHub who opened $urls, so no review started. Start one by hand: $run $urls"
[[ $mine == true ]] || say "you didn't just open $urls, so no review started. Start one by hand: $run $urls"

mkdir -p "$(dirname "$log")"
(nohup "$run" "$urls" </dev/null >>"$log" 2>&1 &)
say "reviewing $urls in a fresh background session; it lands as a PR comment. Log: $log"
