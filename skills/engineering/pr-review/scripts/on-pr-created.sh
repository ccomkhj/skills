#!/usr/bin/env bash
# PostToolUse and PostToolUseFailure hook: after `gh pr create` prints exactly one PR URL, and GitHub confirms that the user
# just opened that PR, start run.sh in the background.
# Both events, because the PR can exist although the command failed: `gh pr create …; gh pr checks` exits 8 while CI is pending.
#
#   on-pr-created.sh           starts the review. Every path exits 0; anything worth knowing goes to systemMessage.
#   on-pr-created.sh --wait    a background hook (asyncRewake) beside it: when that review is done and left something to settle,
#                              it exits 2, which wakes the session that opened the PR to run triage-review. Else it stays silent.
#
# The hj-skills plugin brings both hooks, off until PR_REVIEW_ON_CREATE is set (hooks/hooks.json).
# Without the plugin they go in ~/.claude/settings.json: docs/night-shift/README.md#install in the skills repo.

# A driver that starts the review itself (night-shift) sets this, so a builder still pushing isn't reviewed early.
[[ -n ${PR_REVIEW_HOOK_OFF:-} ]] && exit 0

in=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$in")
[[ $cmd == *"gh pr create"* ]] || exit 0

waits=""; [[ ${1:-} == --wait ]] && waits=1
say() { [[ -z $waits ]] || exit 0; jq -n --arg m "pr-review: $1" '{systemMessage: $m}'; exit 0; }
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

if [[ -n $waits ]]; then
  triage="$(dirname "$run")/../../triage-review/SKILL.md"   # the sibling skill
  [[ -f $triage ]] || exit 0
  IFS=/ read -r _ _ _ owner repo _ number <<<"$urls"
  runs=$(dirname "$log")/$(tr 'A-Z' 'a-z' <<<"${host}_${owner}_$repo")_$number   # one run dir per head, named by run.sh
  while (( SECONDS < 3500 )); do   # the hook's own timeout is 3600
    for dir in "$runs"_*; do
      [[ $(cat "$dir/state" 2>/dev/null) == "done" ]] || continue
      (set -C; : > "$dir/woken") 2>/dev/null || exit 0   # the plugin's hook and a hand-installed one wake once
      [[ $(jq -r .class "$dir/gate.json") == review-required ]] || exit 0
      echo "pr-review finished $urls and left something to settle. Read $triage and follow it with the argument $urls:" \
        "triage every item, end with its report, and change nothing until the user says go." >&2
      exit 2
    done
    sleep "${PR_REVIEW_WAIT_POLL:-10}"
  done
  exit 0
fi

mkdir -p "$(dirname "$log")"
(nohup "$run" "$urls" </dev/null >>"$log" 2>&1 &)
say "reviewing $urls in a fresh background session; it lands as a PR comment. Log: $log"
