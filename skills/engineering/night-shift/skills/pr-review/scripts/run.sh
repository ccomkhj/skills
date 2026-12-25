#!/usr/bin/env bash
# One supervised pr-review run per PR head commit.
#
#   run.sh [--force] <PR URL>      from any directory: each run reviews its own clone, never yours
#
# Pre:  gh is authenticated and can read the PR's repo.
# Post: exit 0 = done (receipt comment found on the PR) or skipped (already running/done);
#       exit 1 = failed: state=failed, run dir and checkout kept a week for inspection, next call retries.
#       The PR carries one pr-review reaction from the first moment: eyes = running, or a person still has to look
#       (review required, stale); +1 = auto-merge in an observe-mode repo; rocket = merged by the gate; confused = the run failed.
#       The review starts at once and CI runs beside it; the session's verdict waits for ci.json. A push while CI still
#       runs supersedes the review: it stops, and the new head is reviewed instead.
#       After the receipt, pr-classify's gate.sh --final decides from verdict.json and reviewers.json, records the status and merges if allowed.
# Run dir: $PR_REVIEW_HOME (default ~/.cache/pr-review)/<host>_<owner>_<repo>_<N>_<head12>/
#          state, proc, session, session_started (epoch; absent if the session never started), pin.json,
#          ci.json ({settled, checks}: written when CI finished, or settled=false when the wait ran out),
#          eligibility.json (the gate before the review), verdict.json (the session's ledger), gate.json (the gate's decision),
#          reviewers.json (who reviewed, from reviewers.sh once the session has ended; empty = not known, and the gate blocks),
#          receipts_before (this head's verdict comments from earlier runs),
#          claude.log, src/ (the checkout). Files are the record and stay. Every directory is scratch and is removed when done:
#          a reviewer's own copies of the checkout run to gigabytes.
set -euo pipefail
{   # one block, so bash parses the whole run before starting it: an edit to this file cannot change a live review

force=0
[[ ${1:-} == --force ]] && { force=1; shift; }
url=${1:?usage: run.sh [--force] <PR URL>}

ROOT=${PR_REVIEW_HOME:-$HOME/.cache/pr-review}
CI_TIMEOUT=${PR_REVIEW_CI_TIMEOUT:-1800}   # seconds the verdict waits for pending CI
CI_GRACE=${PR_REVIEW_CI_GRACE:-20}         # seconds for CI to register its checks on a fresh PR
CI_POLL=${PR_REVIEW_CI_POLL:-30}
self=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/$(basename "${BASH_SOURCE[0]}")
GATE=${PR_REVIEW_GATE:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/../../pr-classify/scripts/gate.sh}   # the sibling skill

dir="" claimed=0 slug="" number="" session_pid=""
log() { echo "run.sh $(date '+%F %T') [${url}]: $*"; }
die() { log "FAILED: $*"; exit 1; }
# Make $1 the PR's only pr-review reaction: a mark left by an earlier head must not vouch for this one.
# Best effort: a missed signal never fails the run.
show() {
  [[ -n $slug && -n $number ]] || return 0
  local host=${slug%%/*} api="repos/${slug#*/}/issues/$number/reactions" me id
  gh api --hostname "$host" "$api" -f content="$1" >/dev/null 2>&1 || true
  me=$(gh api --hostname "$host" user -q .login 2>/dev/null) || return 0
  gh api --hostname "$host" "$api" --paginate 2>/dev/null \
    | jq -r --arg me "$me" --arg keep "$1" \
        '.[] | select(.user.login == $me and .content != $keep and (.content | IN("eyes", "+1", "-1", "rocket", "confused"))) | .id' 2>/dev/null \
    | while read -r id; do gh api --hostname "$host" -X DELETE "$api/$id" >/dev/null 2>&1 || true; done || true
}
# The reaction the gate's decision earns. Only the gate's class counts: the session's is a proposal.
verdict_mark() {
  jq -er 'if .merged then "rocket" elif .class == "auto-merge" then "+1" elif .class == "review-required" then "eyes"
          else error("no class") end' "$1/gate.json" 2>/dev/null
}
# The session runs in the background, so nothing else stops it when this script ends early.
stop_session() {
  [[ -n $session_pid ]] || return 0
  kill "$session_pid" 2>/dev/null || true
  wait "$session_pid" 2>/dev/null || true
  session_pid=""
}
on_exit() {
  local rc=$?
  stop_session
  (( rc != 0 )) || return 0
  if (( claimed )); then echo failed > "$dir/state"; fi
  show confused
}
trap on_exit EXIT

# Canonical identity.
read -r pr_url number base_ref < <(gh pr view "$url" --json url,number,baseRefName -q '"\(.url) \(.number) \(.baseRefName)"') \
  || die "gh can't resolve the PR"
slug=$(sed -E 's#^https://([^/]+)/([^/]+)/([^/]+)/pull/[0-9]+$#\1/\2/\3#' <<<"$pr_url" | tr 'A-Z' 'a-z')

# The author sees at once that a verdict is coming: the review can take half an hour.
show eyes

read -r head base < <(gh pr view "$pr_url" --json headRefOid,baseRefOid -q '"\(.headRefOid) \(.baseRefOid)"')
dir="$ROOT/${slug//\//_}_${number}_${head:0:12}"
src="$dir/src"
url=$pr_url

# Claim the run. mkdir is atomic; an existing dir is reclaimed only if its run is over or its process is gone.
proc_id() { ps -o lstart= -p "$1" 2>/dev/null | tr -s ' '; }
mkdir -p "$ROOT"
if ! mkdir "$dir" 2>/dev/null; then
  # A launcher that just won mkdir has not written its state yet: wait before judging the dir abandoned.
  [[ -f $dir/state ]] || sleep "${PR_REVIEW_CLAIM_WAIT:-2}"
  state=$(cat "$dir/state" 2>/dev/null || echo unknown)
  opid=$(sed -n 1p "$dir/proc" 2>/dev/null || true)
  ostart=$(sed -n 2p "$dir/proc" 2>/dev/null || true)
  # Same pid AND same start time: the original process is still alive, not a recycled pid.
  if [[ $state == running && -n $opid && "$(proc_id "$opid")" == "$ostart" ]]; then
    log "already running (pid $opid): $dir"; exit 0
  fi
  if [[ $state == "done" && $force == 0 ]]; then
    if mark=$(verdict_mark "$dir"); then show "$mark"; fi   # the eyes above replaced it
    log "already reviewed: $dir (rerun with --force)"; exit 0
  fi
  # Reclaiming is exclusive too, or two launchers take over one dead run. A marker a crashed reclaimer left goes stale after a minute.
  [[ -n $(find "$dir/reclaim" -maxdepth 0 -mmin +1 2>/dev/null) ]] && rmdir "$dir/reclaim"
  mkdir "$dir/reclaim" 2>/dev/null || { log "another launcher is reclaiming: $dir"; exit 0; }
  log "reclaiming ($state): $dir"
  rm -rf "$src"
fi
claimed=1
# A failed run nobody retried keeps its checkout; after a week nobody will inspect it.
find "$ROOT" -mindepth 2 -maxdepth 2 -type d -mtime +7 -exec rm -rf {} + 2>/dev/null || true
rm -f "$dir/session_started" "$dir/ci.json"   # an earlier run's CI result must not release this verdict
: > "$dir/reviewers.json"   # nor its reviewers vouch for it: if this run dies early, the gate finds a list it can't read
echo running > "$dir/state"
printf '%s\n%s\n' "$$" "$(proc_id $$)" > "$dir/proc"
rmdir "$dir/reclaim" 2>/dev/null || true

# Pin: the exact head in the run's own clone, so neither a push mid-review nor the author's
# working tree can change what is judged. Blobless: full history (merge-base works), contents on demand.
gh repo clone "${pr_url%/pull/*}" "$src" -- -q --filter=blob:none --no-checkout || die "clone failed"
git -C "$src" fetch -q origin "pull/$number/head" "refs/heads/$base_ref" || die "fetch failed"
git -C "$src" cat-file -e "$head^{commit}" || die "head $head not fetched"
git -C "$src" cat-file -e "$base^{commit}" || die "base $base not fetched"
git -C "$src" checkout -q --detach "$head"
[[ $(git -C "$src" rev-parse HEAD) == "$head" ]] || die "checkout is not at $head"
jq -n --arg url "$pr_url" --arg repo "$slug" --argjson number "$number" --arg base_ref "$base_ref" \
  --arg base "$base" --arg head "$head" --arg checkout "$src" \
  '{url:$url, repo:$repo, number:$number, base_ref:$base_ref, base:$base, head:$head, checkout:$checkout}' > "$dir/pin.json"

# What the gate knows before any review: policy, size, protected paths. The session shows it, so the author sees every reason at once.
"$GATE" "$pr_url" "$head" "$dir" --pre >>"$dir/gate.log" 2>&1 || log "the gate could not check eligibility (see $dir/gate.log)"

# This head's verdict comments on the PR, as node ids.
receipts() {
  gh api --hostname "${slug%%/*}" "repos/${slug#*/}/issues/$number/comments" --paginate \
    -q ".[] | select(.body | contains(\"<!-- pr-review:$head -->\")) | .node_id"
}
# A rerun must publish its own receipt: the one an earlier run left proves nothing about this session.
receipts > "$dir/receipts_before" || die "can't list the PR's comments"

# Fresh headless session. Report-only is enforced here, not just asked for in the skill. The checkout is the PR's own code,
# so its project settings (hooks above all) are untrusted: only the owner's user settings load. The deny rules are
# pattern matches, an accident guard against a session merging, moving a ref or setting a status by itself.
sid=$(uuidgen | tr 'A-Z' 'a-z')
echo "$sid" > "$dir/session"
log "reviewing $head in $dir (session $sid; open with: claude --resume $sid)"
date +%s > "$dir/session_started"   # a caller telling "ran and failed" from "could not run" times the session, not the clone before it
# Headless -p stops background subagents 10 min after the last turn; the classifier runs the suite and outlives that on big PRs.
(cd "$src" && CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 exec claude -p \
      --session-id "$sid" \
      --permission-mode auto \
      --setting-sources "${PR_REVIEW_SETTING_SOURCES:-user}" \
      --add-dir "$dir" \
      --allowedTools "Bash(gh pr view *)" "Bash(gh pr diff *)" "Bash(gh pr checks *)" "Bash(gh pr comment *)" \
                     "Bash(gh issue view *)" "Bash(gh api *)" "Bash(git *)" \
      --disallowedTools "Bash(gh pr merge *)" "Bash(gh pr create *)" "Bash(gh pr close *)" "Bash(gh pr edit *)" \
                        "Bash(gh pr review *)" "Bash(git push *)" "Bash(*gate.sh*)" "Bash(*pulls/*/merge*)" "Bash(*/statuses/*)" \
                        "Bash(*mergePullRequest*)" "Bash(*PullRequestAutoMerge*)" "Bash(*git/refs*)" "Bash(git * push*)" \
      -- "/pr-review $pr_url $dir" </dev/null >"$dir/claude.log" 2>&1) &
session_pid=$!

# The verdict rests on finished CI, not a snapshot of it, so the session waits for ci.json before it decides.
# The verdict's own status is not CI. A session that died has nothing to wait for.
settled=false checks='[]' next=$((SECONDS + CI_GRACE)) deadline=$((SECONDS + CI_GRACE + CI_TIMEOUT))
while kill -0 "$session_pid" 2>/dev/null; do
  if (( SECONDS >= next )); then
    live=$(gh pr view "$pr_url" --json headRefOid -q .headRefOid 2>/dev/null || true)
    if [[ -n $live && $live != "$head" ]]; then
      log "the head moved to ${live:0:12} while CI ran: this review stops, the new head gets one"
      stop_session
      echo superseded > "$dir/state"
      find "$dir" -mindepth 1 -maxdepth 1 -type d -exec rm -rf {} + || log "could not remove all scratch directories in $dir"
      exec "$self" "$pr_url"
    fi
    checks=$(gh pr checks "$pr_url" --json name,bucket,link -q '[.[] | select(.name != "pr-classify")]' 2>/dev/null) && [[ -n $checks ]] || checks='[]'
    if jq -e 'all(.bucket != "pending")' <<<"$checks" >/dev/null; then settled=true; break; fi
    (( SECONDS < deadline )) || break
    next=$((SECONDS + CI_POLL))
  fi
  sleep 1
done
jq -n --argjson settled "$settled" --argjson checks "$checks" '{settled: $settled, checks: $checks}' > "$dir/ci.json.tmp"
mv "$dir/ci.json.tmp" "$dir/ci.json"
rc=0
wait "$session_pid" || rc=$?
session_pid=""

# Who reviewed, for the gate. The session could write the run dir, so a list it left there doesn't count, nor does the
# session id in it: this script's own does.
rm -f "$dir/reviewers.json"
"$(dirname "$self")/reviewers.sh" "$dir" "$sid" > "$dir/reviewers.json" 2>>"$dir/gate.log" \
  || log "could not list who reviewed, so the gate will not merge (see $dir/gate.log)"

# Done means the receipt is on GitHub, not that the model says so: a clean exit without it is a failure,
# and an error after it (the comment is published last) does not undo a published verdict.
[[ -n $(receipts | grep -vxFf "$dir/receipts_before" || true) ]] \
  || die "no pr-review comment for $head on the PR; claude exited $rc (see $dir/claude.log)"
(( rc == 0 )) || log "claude exited $rc after publishing; the receipt is on the PR, so the run counts"
# The gate decides from verdict.json, reviewers.json and live GitHub state, records the status, and merges only when the repo's policy allows.
# The session could write the run dir: a gate.json it left must never be read as the gate's.
rm -f "$dir/gate.json"
"$GATE" "$pr_url" "$head" "$dir" --final >>"$dir/gate.log" 2>&1 || die "the gate could not decide (see $dir/gate.log)"
log "$(tail -n 1 "$dir/gate.log")"
mark=$(verdict_mark "$dir") || die "the gate left no class in $dir/gate.json"
show "$mark"
# One live verdict per head. The earlier one is hidden as outdated, not deleted: links to it still open. Best effort.
while read -r id; do
  gh api --hostname "${slug%%/*}" graphql -f id="$id" -f query='
    mutation($id: ID!) { minimizeComment(input: {subjectId: $id, classifier: OUTDATED}) { clientMutationId } }' \
    >/dev/null 2>&1 || log "could not hide the earlier verdict comment $id"
done < "$dir/receipts_before"
echo "done" > "$dir/state"
find "$dir" -mindepth 1 -maxdepth 1 -type d -exec rm -rf {} + || log "could not remove all scratch directories in $dir"
log "done: $(cat "$dir/state") — $pr_url"
exit
}
