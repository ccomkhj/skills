#!/usr/bin/env bash
# Review one PR head in a fresh headless session, then let pr-classify's gate decide. A script and not the reviewer,
# because the session must neither see the author's chat nor act on its own verdict.
#
#   run.sh [--force] <PR URL>      --force reviews a head again that is already done
#
# Pre:  gh is authenticated and can read the PR's repo.
# Post: exit 0 = done, or skipped because this head is already running or done; exit 1 = failed, its checkout kept a week.
#       The PR carries one reaction: eyes = running; hooray = done, a person has to look (GitHub has no check mark);
#       +1 = auto-merge in an observe-mode repo; rocket = merged by the gate; confused = failed.
#       A push during the review stops it and starts over on the new head.
# Run dir: $PR_REVIEW_HOME (default ~/.cache/pr-review)/<host>_<owner>_<repo>_<N>_<head12>/
#          state, pid (while running), session, session_started (epoch), pin.json, eligibility.json (the gate before the review),
#          verdict.json (the session's ledger), reviewers.json (who really reviewed), gate.json (the decision), claude.log, gate.log.
#          Files stay. Directories, the checkout src/ among them, are scratch: a review's copies run to gigabytes.
set -euo pipefail
{   # one block, so bash parses the whole run before starting it: an edit to this file cannot change a live review

force=0
[[ ${1:-} == --force ]] && { force=1; shift; }
url=${1:?usage: run.sh [--force] <PR URL>}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
root=${PR_REVIEW_HOME:-$HOME/.cache/pr-review}
gate=${PR_REVIEW_GATE:-$here/../../pr-classify/scripts/gate.sh}   # the sibling skill

log() { echo "run.sh $(date '+%F %T') [$url]: $*"; }
die() { log "FAILED: $*"; exit 1; }
api() { gh api --hostname "$host" "$@"; }
scrub() { find "$dir" -mindepth 1 -maxdepth 1 -type d -exec rm -rf {} + || log "could not remove all scratch directories in $dir"; }
# How many verdict comments this head has. Fails when GitHub doesn't say: reading that as none would let an old comment pass as new.
receipts() {
  local ids
  ids=$(api "repos/$repo/issues/$number/comments" --paginate -q ".[] | select(.body | contains(\"<!-- pr-review:$head -->\")) | .id") || return 1
  grep -c . <<<"$ids" || true
}
# Make $1 the PR's only pr-review reaction: a mark left by an earlier head must not vouch for this one. Best effort.
show() {
  local reactions="repos/$repo/issues/$number/reactions" me id
  api "$reactions" -f content="$1" >/dev/null 2>&1 || true
  me=$(api user -q .login 2>/dev/null) || return 0
  api "$reactions" --paginate 2>/dev/null \
    | jq -r --arg me "$me" --arg keep "$1" \
        '.[] | select(.user.login == $me and .content != $keep and (.content | IN("eyes", "+1", "-1", "rocket", "hooray", "confused"))) | .id' 2>/dev/null \
    | while read -r id; do api -X DELETE "$reactions/$id" >/dev/null 2>&1 || true; done || true
}

## Pin the head. The gate is told this head, never one the session wrote.
pr=$(gh pr view "$url" --json url,number,baseRefName,headRefOid,baseRefOid \
  -q '"\(.url) \(.number) \(.baseRefName) \(.headRefOid) \(.baseRefOid)"') || die "gh can't resolve the PR"
read -r url number base_ref head base <<<"$pr"
[[ $url =~ ^https://([^/]+)/([^/]+/[^/]+)/pull/[0-9]+$ ]] || die "not a PR URL"
host=${BASH_REMATCH[1]} repo=${BASH_REMATCH[2]}
dir=$root/$(tr 'A-Z' 'a-z' <<<"${host}_${repo/\//_}")_${number}_${head:0:12}
src=$dir/src session=""

## One run per head. The pid file is created atomically; one whose process is no longer a run.sh was left by a killed run.
mkdir -p "$dir"
if ! (set -C; echo $$ > "$dir/pid") 2>/dev/null; then
  [[ $(ps -o command= -p "$(cat "$dir/pid")" 2>/dev/null) == *run.sh* ]] && { log "already running: $dir"; exit 0; }
  echo $$ > "$dir/pid"
fi
finish() {
  [[ -z $session ]] || kill "$session" 2>/dev/null || true
  if [[ $(cat "$dir/state" 2>/dev/null) != "done" ]]; then echo failed > "$dir/state"; show confused; fi
  rm -f "$dir/pid"
}
trap finish EXIT
if [[ $(cat "$dir/state" 2>/dev/null) == "done" ]] && (( ! force )); then log "already reviewed: $dir (rerun with --force)"; exit 0; fi
echo running > "$dir/state"
show eyes
rm -f "$dir"/{verdict,reviewers,gate}.json   # an earlier run's results must not vouch for this one
scrub
find "$root" -mindepth 2 -maxdepth 2 -type d -mtime +7 -exec rm -rf {} + 2>/dev/null || true

## The review gets its own clone, so neither a push nor the author's working tree changes what is judged.
gh repo clone "${url%/pull/*}" "$src" -- -q --filter=blob:none --no-checkout || die "clone failed"
git -C "$src" fetch -q origin "pull/$number/head" "refs/heads/$base_ref" || die "fetch failed"
git -C "$src" cat-file -e "$base^{commit}" || die "base $base not fetched"
git -C "$src" checkout -q --detach "$head" || die "head $head not fetched"
jq -n --arg url "$url" --arg base "$base" --arg head "$head" --arg checkout "$src" \
  '{url: $url, base: $base, head: $head, checkout: $checkout}' > "$dir/pin.json"
"$gate" "$url" "$head" "$dir" --pre >>"$dir/gate.log" 2>&1 || log "the gate could not check eligibility (see $dir/gate.log)"
before=$(receipts) || die "can't list the PR's comments"

## The session. Only user settings load: the PR's own, hooks above all, are untrusted. The deny rules are pattern matches,
## an accident guard against merging, moving a ref or setting a status. The ceiling lets background reviewers outlast 10 minutes.
sid=$(uuidgen | tr 'A-Z' 'a-z')
echo "$sid" > "$dir/session"
date +%s > "$dir/session_started"   # job.sh times the session by it, not the clone before
log "reviewing $head in $dir (session $sid; open with: claude --resume $sid)"
(cd "$src" && CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 exec claude -p \
      --session-id "$sid" \
      --permission-mode auto \
      --setting-sources "${PR_REVIEW_SETTING_SOURCES:-user}" \
      --add-dir "$dir" \
      --allowedTools "Bash(gh pr view *)" "Bash(gh pr diff *)" "Bash(gh pr comment *)" \
                     "Bash(gh issue view *)" "Bash(gh api *)" "Bash(git *)" \
      --disallowedTools "Bash(gh pr merge *)" "Bash(gh pr create *)" "Bash(gh pr close *)" "Bash(gh pr edit *)" \
                        "Bash(gh pr review *)" "Bash(git push *)" "Bash(*gate.sh*)" "Bash(*pulls/*/merge*)" "Bash(*/statuses/*)" \
                        "Bash(*mergePullRequest*)" "Bash(*PullRequestAutoMerge*)" "Bash(*git/refs*)" "Bash(git * push*)" \
      -- "/pr-review $url $dir" </dev/null >"$dir/claude.log" 2>&1) &
session=$! rc=0 next=0
while kill -0 "$session" 2>/dev/null; do
  sleep 1
  (( SECONDS >= next )) || continue
  next=$((SECONDS + ${PR_REVIEW_HEAD_POLL:-30}))
  live=$(gh pr view "$url" --json headRefOid -q .headRefOid 2>/dev/null) || continue
  [[ -n $live && $live != "$head" ]] || continue
  log "head moved to ${live:0:12}; starting over"
  kill "$session" 2>/dev/null || true
  wait "$session" 2>/dev/null || true
  echo superseded > "$dir/state"
  scrub
  rm -f "$dir/pid"
  exec "$here/run.sh" "$url"
done
wait "$session" || rc=$?
session=""

## Decide. The comment is posted last, so it means the review finished, whatever the exit code.
after=$(receipts) || die "can't list the PR's comments"
(( after > before )) || die "no new pr-review comment for $head on the PR; claude exited $rc (see $dir/claude.log)"
(( rc == 0 )) || log "claude exited $rc after publishing; the comment is on the PR, so the run counts"
rm -f "$dir"/{reviewers,gate}.json   # the session could write the run dir: only this script's copies count
"$here/reviewers.sh" "$dir" "$sid" > "$dir/reviewers.json" 2>>"$dir/gate.log" \
  || log "could not list who reviewed, so the gate will not merge (see $dir/gate.log)"
"$gate" "$url" "$head" "$dir" --final >>"$dir/gate.log" 2>&1 || die "the gate could not decide (see $dir/gate.log)"
mark=$(jq -er 'if .merged then "rocket" elif .class == "auto-merge" then "+1" elif .class == "review-required" then "hooray"
               else error("no class") end' "$dir/gate.json" 2>/dev/null) || die "the gate left no class in $dir/gate.json"
show "$mark"
echo "done" > "$dir/state"
scrub
log "done: $(tail -n 1 "$dir/gate.log")"
exit
}
