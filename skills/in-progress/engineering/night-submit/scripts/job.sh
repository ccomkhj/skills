#!/usr/bin/env bash
# night-shift job driver: one overnight coding job, from a fixed spec and check to a reviewed PR.
#
#   job.sh new <repo dir | GitHub URL> <spec.md> <check.sh> [--issue <GitHub issue URL>] [--allow-unprotected]
#   job.sh start <job>     detach the driver under caffeinate -i; safe to close the terminal
#   job.sh resume <job>    the same, after a reboot or a killed driver
#   job.sh run <job>       the driver loop itself (what start detaches)
#   job.sh status [job]
#
# Job dir $NIGHT_SHIFT_HOME (default ~/.cache/night-shift)/<job>/:
#   spec.md, check.sh    read-only copies; `check.sh <checkout>` exits 0 when the spec is met
#   job.json             repo, clone_url, base, branch, issue, credentials (at submit)
#   session, state, proc, clone/, attempts.log, baseline.log, smoke.log, claude.log, review.log, result.md
#   accept/, accept.log, accepted (PR head the check passed at); decisions.md and blocked are the builder's
# States: new, building, reviewing; end states merged | ready | review | needs-human | failed; refused (preflight).
# Every step is derived from what exists (blocked, the PR, the check, the verdict), so a crash or rerun converges.
set -uo pipefail

ROOT=${NIGHT_SHIFT_HOME:-$HOME/.cache/night-shift}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# pr-review and pr-classify sit beside this skill in a flat install (npx skills), under skills/engineering in the repo.
PEERS=$HERE/../..; [[ -d $PEERS/pr-review ]] || PEERS=$HERE/../../../../engineering
REVIEW=${NIGHT_SHIFT_REVIEW:-$PEERS/pr-review/scripts/run.sh}
PR_ROOT=${PR_REVIEW_HOME:-$HOME/.cache/pr-review}
MAX_ATTEMPTS=${NIGHT_SHIFT_MAX_ATTEMPTS:-6}       # attempts that ran: builds, fixes and reviews together
DEADLINE=${NIGHT_SHIFT_DEADLINE:-36000}           # seconds, per driver run
MIN_RUN=${NIGHT_SHIFT_MIN_RUN:-60}                # a session shorter than this could not run (usage limit, auth): back off only
BACKOFF=${NIGHT_SHIFT_BACKOFF:-60}                # seconds after an attempt; doubles while attempts cannot run
BACKOFF_MAX=${NIGHT_SHIFT_BACKOFF_MAX:-1800}
BUILD_TIMEOUT=${NIGHT_SHIFT_BUILD_TIMEOUT:-10800}
REVIEW_TIMEOUT=${NIGHT_SHIFT_REVIEW_TIMEOUT:-7200}
CHECK_TIMEOUT=${NIGHT_SHIFT_CHECK_TIMEOUT:-3600}
SMOKE_TIMEOUT=${NIGHT_SHIFT_SMOKE_TIMEOUT:-180}
MIN_BATTERY=${NIGHT_SHIFT_MIN_BATTERY:-50}        # percent; on battery, preflight needs more than this
LOCK=$ROOT/.lock                                  # held by the one live driver: one job per machine
REF=$HERE/../references
EVIDENCE=$PEERS/pr-classify/references/evidence.md   # what a PR must carry to auto-merge
CLAUDE_HOME=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
# What the build session may do. Preflight's smoke call uses the same flags, so it proves the night's own setup.
BUILD_FLAGS=(--permission-mode auto --strict-mcp-config --mcp-config '{"mcpServers":{}}'
  --disallowedTools "Bash(gh pr merge *)" "Bash(git push --force*)" "Bash(git push -f*)"
                    "Bash(git push * --force*)" "Bash(git push * -f*)" "Bash(git push * +*)" "Bash(*pulls/*/merge*)" "Bash(*gate.sh*)"
                    "Bash(*mergePullRequest*)" "Bash(*PullRequestAutoMerge*)" "Bash(*git/refs*)")

id="" J="" claimed=0 failures=0 deadline=0 ran_for=0
repo="" clone_url="" base="" branch="" issue="" pr_url="" pr_head="" why="" action="" vfile="" cred="" cred_env=()
stage="" lead=""

log() { local line; line="$(date '+%F %T') $*"; echo "$line" >&2; if [[ -d $J ]]; then echo "$line" >> "$J/attempts.log"; fi; }
is_end() { case $1 in merged|ready|review|needs-human|failed|refused) return 0 ;; esac; return 1; }
trap 'if (( claimed )); then rm -rf "$LOCK"; fi' EXIT

# Runs "$@" in its own process group and kills the whole group after $1 seconds: claude -p has no
# timeout of its own, and the processes its tools started must not outlive it. Exit 124 on timeout only:
# a command something else killed exits 128 + its signal, so the log tells a crash from a timeout.
with_timeout() {
  perl -e '
    my $t = shift; my $pid = fork // die "fork: $!";
    if (!$pid) { setpgrp; exec @ARGV or die "exec $ARGV[0]: $!\n" }
    my $late = 0;   # a command that traps TERM and exits 0 still timed out
    $SIG{ALRM} = sub { $late = 1; kill "TERM", -$pid; $SIG{ALRM} = sub { kill "KILL", -$pid }; alarm 10 };
    alarm $t; waitpid $pid, 0; exit($late ? 124 : $? & 127 ? 128 + ($? & 127) : $? >> 8)' "$@"
}

# $1 capped by the time left to the deadline, so no stage outlives the job. Never 0: alarm 0 means no timeout.
within() { local left=$((deadline - SECONDS)); echo $(( left < 1 ? 1 : left < $1 ? left : $1 )); }

# HTTPS with gh as the only credential helper, so GH_TOKEN, when set, decides what a push can reach.
fresh_clone() { git -c credential.helper= -c 'credential.helper=!gh auth git-credential' clone -q "$@"; }

# The one place that picks the build's GitHub credentials. A token scoped to the repo, from the Keychain,
# is the real boundary (deny rules are only pattern matches); without one the build uses the normal gh login.
credentials() {
  local tok
  if tok=$(security find-generic-password -s night-shift -a "$repo" -w 2>/dev/null) && [[ -n $tok ]]; then
    cred_env=("GH_TOKEN=$tok"); cred="Keychain token night-shift/$repo"
  else
    cred_env=(-u GH_TOKEN); cred="normal gh login (no Keychain token night-shift/$repo)"
  fi
}

## Claim: mkdir is the lock. A lock is taken over only when the driver it names is gone.
proc_id() { ps -o lstart= -p "$1" 2>/dev/null | tr -s ' '; }
alive() { # $1 job dir: its recorded driver still runs (same pid AND start time, not a recycled pid)
  local pid start
  { read -r pid; IFS= read -r start; } 2>/dev/null < "$1/proc" || return 1
  [[ -n $pid && "$(proc_id "$pid")" == "$start" ]]
}
holder() { # prints the job whose live driver holds the lock
  local j
  [[ -d $LOCK ]] || return 1
  [[ -f $LOCK/job ]] || sleep 2   # a driver that just won mkdir has not named its job yet
  j=$(cat "$LOCK/job" 2>/dev/null) && alive "$ROOT/$j" && echo "$j"
}
refuse_if_running() {
  local other
  other=$(holder) || return 0
  [[ $other == "$id" ]] && { echo "job $id is already running" >&2; exit 0; }
  echo "refused: job $other is running; one job at a time" >&2; exit 1
}
claim() {
  mkdir -p "$ROOT"
  if ! mkdir "$LOCK" 2>/dev/null; then
    refuse_if_running
    # Taking over is exclusive too, or two drivers take over one dead lock. A crashed taker's marker goes stale after a minute.
    if [[ -n $(find "$LOCK/reclaim" -maxdepth 0 -mmin +1 2>/dev/null) ]]; then rmdir "$LOCK/reclaim"; fi
    mkdir "$LOCK/reclaim" 2>/dev/null || { echo "another driver is taking over the lock" >&2; exit 1; }
    log "taking over the lock from a driver that is gone"
  fi
  claimed=1
  printf '%s\n%s\n' "$$" "$(proc_id $$)" > "$J/proc"
  echo "$id" > "$LOCK/job"   # after proc: whoever reads this name must find a live proc
  rmdir "$LOCK/reclaim" 2>/dev/null || true
}

load() {
  id=$1 J=$ROOT/$1
  [[ $id != */* && -f $J/state ]] || { echo "no job $id under $ROOT" >&2; exit 1; }
}

## End of a job: result.md, one comment on the spec issue, then the state.
finish() { # $1 end state, $2 why
  local marker="<!-- night-shift:$id -->" failing
  {
    echo "## night-shift $id: $1"; echo; echo "$2"; echo
    if [[ -n $pr_url ]]; then
      echo "- PR: $pr_url"
      # Asked of GitHub here, not taken from the verdict: the review lists only the checks it blames on the PR.
      if failing=$(gh pr checks "$pr_url" --json name,bucket -q '[.[] | select(.bucket == "fail") | .name] | join(", ")' 2>/dev/null); then
        if [[ -n $failing ]]; then echo "- Failing checks on the PR: $failing"; fi
      else echo "- Checks: gh listed none (the PR has no checks, or gh failed)"; fi
    fi
    echo "- Job dir: \`$J\` (log attempts.log, decision trail decisions.md)"
    echo "- Build session: \`cd $J/clone && claude --resume $(cat "$J/session")\`"
    if [[ -s $J/decisions.md ]]; then   # the builder's choices are the owner's to accept, whatever the verdict
      printf '\n<details><summary>What the builder decided where the spec was silent</summary>\n\n````\n'
      head -c 6000 "$J/decisions.md"; printf '\n````\n</details>\n'
    fi
  } > "$J/result.md"
  if gh issue view "$issue" --json comments -q '.comments[].body' 2>/dev/null | grep -qF "$marker"; then
    log "the spec issue already has this job's comment"
  elif { cat "$J/result.md"; echo; echo "$marker"; } | gh issue comment "$issue" --body-file - >/dev/null; then
    log "commented on $issue"
  else
    log "could not comment on $issue"
  fi
  echo "$1" > "$J/state"
  log "END $1: $2"
  exit 0
}
die() { log "driver error: $*"; finish failed "The driver stopped: $*"; }

## Accept: delivery (an open PR linking the spec issue) and acceptance (the check at its head) are different facts.
reject() { why=$1; log "accept: $1"; }
accepted() { # 0 accepted, 1 not yet (build), 2 cannot tell now (retry), 3 the branch's PR was merged. Sets pr_url, pr_head.
  local prs limit rc
  prs=$(gh pr list -R "$repo" --head "$branch" --state open --json url,headRefOid,body,isDraft) \
    || { log "accept: gh cannot list PRs; retrying later"; return 2; }
  pr_url=$(jq -r '.[0].url // empty' <<<"$prs"); pr_head=$(jq -r '.[0].headRefOid // empty' <<<"$prs")
  if [[ -z $pr_url ]]; then
    # The gate merges the PR, so an open one is gone after a merge: the job is over, never rebuilt.
    prs=$(gh pr list -R "$repo" --head "$branch" --state merged --json url,headRefOid) \
      || { log "accept: gh cannot list merged PRs; retrying later"; return 2; }
    pr_url=$(jq -r '.[0].url // empty' <<<"$prs"); pr_head=$(jq -r '.[0].headRefOid // empty' <<<"$prs")
    [[ -n $pr_url ]] && return 3
    reject "no open PR for $branch"; return 1
  fi
  [[ $(jq -r '.[0].isDraft // false' <<<"$prs") == false ]] || { reject "the PR is a draft; it must be ready for review"; return 1; }
  # Whole URLs, not a substring: issues/1 must not match a body that links issues/10.
  jq -e --arg i "$issue" '[.[0].body // "" | scan("https://github\\.com/[^/\\s]+/[^/\\s]+/issues/[0-9]+")] | index($i) != null' <<<"$prs" >/dev/null \
    || { reject "the PR body does not link the spec issue $issue"; return 1; }
  [[ $(cat "$J/accepted" 2>/dev/null) == "$pr_head" ]] && return 0
  rm -rf "$J/accept"
  fresh_clone --branch "$branch" "$clone_url" "$J/accept" || { log "accept: cannot clone $clone_url; retrying later"; return 2; }
  [[ $(git -C "$J/accept" rev-parse HEAD) == "$pr_head" ]] \
    || { log "accept: $branch is not at the PR head ${pr_head:0:12} yet; retrying later"; return 2; }
  limit=$(within "$CHECK_TIMEOUT")
  with_timeout "$limit" "$J/check.sh" "$J/accept" </dev/null > "$J/accept.log" 2>&1; rc=$?
  if (( rc == 0 )); then echo "$pr_head" > "$J/accepted"; log "accept: check passes at ${pr_head:0:12}"; return 0; fi
  if (( rc == 124 )); then reject "check.sh did not finish within ${limit}s on a fresh clone of the PR head ${pr_head:0:12}"; return 1; fi
  reject "check.sh fails on a fresh clone of the PR head ${pr_head:0:12}: $(tail -n 5 "$J/accept.log")"; return 1
}

## Verdict: the gate's decision, trusted only for the live head and a review of it that is not stale.
# Never run.sh's exit code, never the PR comment. Run dir naming is run.sh's: <host>_<owner>_<repo>_<N>_<head12>, lowercased.
run_dir() { echo "$PR_ROOT/$(tr '[:upper:]' '[:lower:]' <<<"github.com_${repo//\//_}")_${pr_url##*/}_${pr_head:0:12}"; }
trusted() {
  jq -e --arg h "$pr_head" '.head == $h and .stale == false' "$(run_dir)/verdict.json" >/dev/null 2>&1 \
    && jq -er --arg h "$pr_head" 'select(.head == $h) | .class' "$(run_dir)/gate.json" 2>/dev/null
}
verdict() { # sets action (the gate's class), vfile, gfile
  vfile=$(run_dir)/verdict.json gfile=$(run_dir)/gate.json
  [[ -f $vfile && -f $gfile ]] || { log "review: no verdict.json and gate.json for ${pr_head:0:12}"; return 1; }
  action=$(trusted) && return 0
  log "review: verdict for $(jq -r .head "$vfile") (stale: $(jq -r .stale "$vfile")), gate for $(jq -r .head "$gfile"): not the live head ${pr_head:0:12}; not trusted"
  return 1
}
# The next step for an accepted PR: an end state, a fix (one more build attempt, briefed with what a commit can clear), or a review.
decide() {
  local owner
  stage=review why="pr-review left no trusted verdict for the PR head ${pr_head:0:12}"
  verdict || return 0
  owner=$(jq -r '.reasons[] | select(.by != "author") | "- \(.text)"' "$gfile")
  case $action in
    auto-merge)
      finish ready "Auto-merge: every claim proven and checks green. This repo's policy only observes, so merging stays yours." ;;
    review-required)
      if jq -e '[.reasons[] | select(.kind != "pending")] | length == 0' "$gfile" >/dev/null; then
        # Only something that clears by itself (a running check, mergeability not computed): judge again, within the attempt cap.
        log "review: only pending reasons at ${pr_head:0:12}; reviewing again"
        why="the gate is waiting on: $(jq -r '[.reasons[].text] | join("; ")' "$gfile")"
      elif jq -e '[.reasons[] | select(.by == "author")] | length > 0' "$gfile" >/dev/null; then
        stage=build lead=fix.md why="Review required at ${pr_head:0:12}. What a commit can clear:
$(jq -r '.reasons[] | select(.by == "author") | "- \(.text)"' "$gfile")
$(jq -r '(.issues[]? | "- [\(.risk)] \(.where): \(.title). Evidence: \(.evidence)"), (.failed_checks[]? | "- Failed check: \(.)")' "$vfile")${owner:+
What only the owner can clear (leave it, it is in the review comment):
$owner}"
      else finish review "Review required: what is left needs a person. The review comment on the PR has the detail.
$owner"; fi ;;
    *) log "review: unknown class '$action'; not trusted" ;;
  esac
}

## Stages: one attempt each.
fill() { # $1 template in references/, with the job's facts in place of {{...}}
  local t; t=$(<"$REF/$1")
  t=${t//'{{JOB}}'/"$J"}; t=${t//'{{BRANCH}}'/"$branch"}; t=${t//'{{BASE}}'/"$base"}
  t=${t//'{{ISSUE}}'/"$issue"}; t=${t//'{{WHY}}'/"$why"}
  if [[ $t == *'{{EVIDENCE}}'* ]]; then t=${t//'{{EVIDENCE}}'/"$(cat "$EVIDENCE")"}; fi
  printf '%s\n' "$t"
}
build() {
  local sid mode prompt t0
  sid=$(cat "$J/session")
  echo building > "$J/state"
  # The transcript exists once the session has started: create it the first time, resume it after.
  if compgen -G "$CLAUDE_HOME/projects/*/$sid.jsonl" >/dev/null; then
    mode=(--resume "$sid"); prompt="$(fill "$lead")"$'\n\n'"$(fill unattended.md)"
  else
    mode=(--session-id "$sid"); prompt="/pstack:poteto-mode $(fill kickoff.md)"
  fi
  credentials
  log "build: claude ${mode[0]} $sid at $(git -C "$J/clone" rev-parse --short HEAD), credentials: $cred"
  echo "=== $(date '+%F %T') ${mode[0]}" >> "$J/claude.log"
  t0=$SECONDS
  (cd "$J/clone" && PR_REVIEW_HOOK_OFF=1 CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 with_timeout "$(within "$BUILD_TIMEOUT")" \
    env "${cred_env[@]}" claude -p "${mode[@]}" --add-dir "$J" "${BUILD_FLAGS[@]}" \
      -- "$prompt" </dev/null >> "$J/claude.log" 2>&1)
  log "build: exit $?"
  ran_for=$((SECONDS - t0))
}
review() {
  local t0 started
  t0=$(date +%s)
  echo reviewing > "$J/state"
  log "review: $pr_url at ${pr_head:0:12}"
  # --force: a finished run that left no trusted verdict must run again; run.sh leaves a live run alone either way.
  with_timeout "$(within "$REVIEW_TIMEOUT")" "$REVIEW" --force "$pr_url" </dev/null >> "$J/review.log" 2>&1
  log "review: run.sh exit $? (not used to decide)"
  # Only the session's own time says whether it could run: run.sh clones first, and its own time says nothing about the session.
  started=$(cat "$(run_dir)/session_started" 2>/dev/null)
  # After a killed driver its review lives on, and run.sh leaves a live run alone: say so, or the backoff reads as a failure.
  if [[ $(cat "$(run_dir)/state" 2>/dev/null) == running ]]; then log "review: a run for ${pr_head:0:12} is already live; waiting for its verdict"; fi
  ran_for=0; if (( ${started:-0} >= t0 )); then ran_for=$(( $(date +%s) - started )); fi
}
# A review moves neither the clone nor the decision log: its progress is a trusted decision.
progress() { git -C "$J/clone" rev-parse HEAD; cksum 2>/dev/null < "$J/decisions.md"; trusted; }

## The one resume rule, for every stage.
drive() {
  local ran=0 stuck=0 nap=$BACKOFF before
  deadline=$((SECONDS + DEADLINE))
  while :; do
    [[ -f $J/blocked ]] && finish needs-human "The builder stopped for a person: $(head -c 2000 "$J/blocked")"
    accepted
    case $? in
      0) decide ;;
      1) stage=build lead=resume.md ;;
      3) if [[ $(jq -r --arg h "$pr_head" 'select(.head == $h) | .merged' "$(run_dir)/gate.json" 2>/dev/null) == true ]]; then
           finish merged "The gate merged the PR at ${pr_head:0:12}: every claim proven, checks green, the repo's policy allows it."
         else finish merged "The PR was merged at ${pr_head:0:12}, not by the gate."; fi ;;
      *) stage="" ;;
    esac
    (( SECONDS < deadline )) || finish needs-human "Deadline: no PR passed both the check and the review within ${DEADLINE}s. Last: ${why:-see attempts.log}"
    (( ran < MAX_ATTEMPTS )) || finish needs-human "$MAX_ATTEMPTS attempts ran without a PR that passed both the check and the review. Last: ${why:-see attempts.log}"
    if [[ -n $stage ]]; then
      before=$(progress)
      $stage
      if (( ran_for < MIN_RUN )); then
        log "$stage: its session ran ${ran_for}s, so it could not run; backing off"
      else
        ran=$((ran + 1)) nap=$BACKOFF
        if [[ $(progress) != "$before" ]]; then stuck=0
        elif (( ++stuck >= 2 )); then
          finish needs-human "No progress: two attempts in a row changed neither the clone HEAD, the decision log nor the verdict. Last: ${why:-see attempts.log}"
        fi
      fi
    fi
    sleep "$nap"; nap=$((nap * 2 > BACKOFF_MAX ? BACKOFF_MAX : nap * 2))
  done
}

cmd_run() {
  load "$1"
  if is_end "$(cat "$J/state")"; then echo "job $id already ended: $(cat "$J/state")" >&2; exit 0; fi
  claim
  { read -r repo; read -r clone_url; read -r base; read -r branch; read -r issue; } \
    < <(jq -r '.repo, .clone_url, .base, .branch, .issue' "$J/job.json") || die "job.json is unreadable"
  [[ -d $J/clone/.git ]] || die "the job clone $J/clone is missing"
  log "driver $$ started: deadline ${DEADLINE}s, at most $MAX_ATTEMPTS attempts"
  drive
}

cmd_start() {
  load "$1"
  if is_end "$(cat "$J/state")"; then echo "job $id already ended: $(cat "$J/state")" >&2; exit 0; fi
  refuse_if_running
  # caffeinate -i: this Mac idle-sleeps after a minute even on AC.
  nohup caffeinate -i "$HERE/job.sh" run "$id" </dev/null >> "$J/driver.log" 2>&1 &
  echo "started $id (pid $!). Log: $J/attempts.log. Check: $HERE/job.sh status $id"
}

cmd_status() {
  local d st dirs
  if (( $# )); then load "$1"; dirs=("$J"); else dirs=("$ROOT"/*); fi
  for d in "${dirs[@]}"; do
    [[ -f $d/state ]] || continue
    st=$(cat "$d/state")
    if alive "$d"; then echo "${d##*/}  $st (driver pid $(head -n 1 "$d/proc"))"; else echo "${d##*/}  $st"; fi
    echo "  last: $(tail -n 1 "$d/attempts.log" 2>/dev/null)"
    if is_end "$st"; then echo "  result: $d/result.md"
    elif ! alive "$d"; then echo "  resume: $HERE/job.sh resume ${d##*/}"; fi
  done
}

# The reviewer sees the spec only through the issue, so the check that defines done has to be there too.
check_section() {
  printf '\n## Acceptance check\n\nDone means this script exits 0, run as `check.sh <checkout>` on a fresh clone of the PR head.\n\n````bash\n'
  cat "$J/check.sh"; printf '````\n'
}

## new: the job dir, its own clone, and preflight. Hard checks refuse the job; notes only inform.
ok() { log "ok    $*"; }
bad() { log "FAIL  $*"; failures=$((failures + 1)); }
note() { log "note  $*"; }
usage() { sed -n '4,8p' "$0" >&2; exit 2; }
cmd_new() {
  (( $# >= 3 )) || usage
  local src=$1 spec=$2 check=$3 allow_unprotected=0 url perm rc title power pct
  shift 3
  while (( $# )); do
    case $1 in
      --issue) issue=${2:-}; shift 2 || usage ;;
      --allow-unprotected) allow_unprotected=1; shift ;;
      *) usage ;;
    esac
  done
  [[ -f $spec ]] || { echo "no spec file: $spec" >&2; exit 1; }
  [[ -f $check && -x $check ]] || { echo "check must be an executable file: $check" >&2; exit 1; }
  url=$src
  if [[ -d $src ]]; then url=$(git -C "$src" remote get-url origin) || { echo "$src has no origin remote" >&2; exit 1; }; fi
  repo=$(sed -nE 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/]+/[^/]+)$#\2#p' <<<"${url%/}")
  repo=${repo%.git}
  [[ -n $repo ]] || { echo "not a GitHub repo: $url" >&2; exit 1; }
  # GitHub issues only for now. A Linear issue would be accepted here and commented on through its API in finish().
  [[ -z $issue || $issue =~ ^https://github\.com/[^/]+/[^/]+/issues/[0-9]+$ ]] \
    || { echo "--issue must be a GitHub issue URL; Linear issues are not supported yet" >&2; exit 1; }

  id=${repo#*/}-$(date +%Y%m%d-%H%M)-$(printf %04x $RANDOM) J=$ROOT/$id
  branch=night-shift/$id clone_url=https://github.com/$repo.git
  mkdir -p "$ROOT" && mkdir "$J" || exit 1
  cp "$spec" "$J/spec.md" && cp "$check" "$J/check.sh" && chmod a-w "$J/spec.md" "$J/check.sh" || exit 1
  uuidgen | tr '[:upper:]' '[:lower:]' > "$J/session"
  log "new job $id for $repo"

  if read -r base perm < <(gh repo view "$repo" --json defaultBranchRef,viewerPermission \
                             -q '"\(.defaultBranchRef.name) \(.viewerPermission)"') && [[ -n $base ]]; then
    case $perm in ADMIN|MAINTAIN|WRITE) ok "push rights on $repo ($perm)" ;; *) bad "no push rights on $repo ($perm)" ;; esac
    if [[ $(gh api "repos/$repo/branches/$base" -q .protected 2>/dev/null) == true ]]; then ok "$base is protected"
    elif (( allow_unprotected )); then note "$base is NOT protected (allowed by --allow-unprotected)"
    else bad "$base is not protected: protect it or pass --allow-unprotected"; fi
  else
    bad "gh cannot read $repo"; base=""
  fi
  if [[ -n $base ]] && fresh_clone --branch "$base" "$clone_url" "$J/clone"; then
    git -C "$J/clone" checkout -q -b "$branch"
    git -C "$J/clone" config credential.helper ''
    git -C "$J/clone" config --add credential.helper '!gh auth git-credential'
    with_timeout "$CHECK_TIMEOUT" "$J/check.sh" "$J/clone" </dev/null > "$J/baseline.log" 2>&1; rc=$?
    if (( rc == 0 )); then bad "check.sh passes at $base, so it cannot tell done from not done"
    else ok "check.sh is red at $base (exit $rc). Confirm it fails for the right reason ($J/baseline.log):"
      tail -n 40 "$J/baseline.log" | sed 's/^/    | /' >&2
    fi
  else
    bad "cannot clone $clone_url at ${base:-its default branch}"
  fi
  power=$(pmset -g batt 2>/dev/null); pct=$(grep -Eo '[0-9]+%' <<<"$power" | head -n 1); pct=${pct%\%}
  if grep -q "AC Power" <<<"$power"; then ok "on AC power"
  elif (( ${pct:-0} > MIN_BATTERY )); then ok "on battery at $pct% (above $MIN_BATTERY%)"
  else bad "on battery at ${pct:-?}%: plug in, or charge above $MIN_BATTERY%"; fi
  if ioreg -r -k AppleClamshellState -d 1 2>/dev/null | grep -q '"AppleClamshellState" = Yes'; then
    bad "the lid is closed: caffeinate -i does not cover a closed lid"
  else ok "lid open: keep it open overnight"; fi
  credentials; ok "build credentials: $cred"
  if compgen -G "$CLAUDE_HOME/plugins/cache/*/pstack" >/dev/null; then ok "pstack is installed"
  else bad "the pstack plugin is not installed: the build is /pstack:poteto-mode"; fi
  if [[ -f $CLAUDE_HOME/skills/pr-review/SKILL.md ]]; then ok "/pr-review is linked"
  else bad "no /pr-review skill in $CLAUDE_HOME/skills, so the review session could not start: run sync.sh"; fi
  # A broken sign-in or a spent usage limit would otherwise cost the whole night in backoff.
  if [[ -d $J/clone ]] && (cd "$J/clone" && with_timeout "$SMOKE_TIMEOUT" env "${cred_env[@]}" claude -p --no-session-persistence \
       "${BUILD_FLAGS[@]}" -- "Reply with the one word: ok" </dev/null > "$J/smoke.log" 2>&1); then
    ok "a headless claude session runs with the build's flags"
  else
    bad "a headless claude session cannot run with the build's flags: $(tail -n 3 "$J/smoke.log" 2>/dev/null)"
  fi
  compgen -G "$CLAUDE_HOME/plugins/cache/*/cursor-team-kit" >/dev/null \
    || note "cursor-team-kit is not installed: the build will skip /deslop and the comment pass"
  command -v codex >/dev/null || note "codex is not installed: the build has no cross-vendor seat"

  if (( failures )); then echo refused > "$J/state"; log "refused: $failures hard check(s) failed"; exit 1; fi
  if [[ -z $issue ]]; then
    title=$(grep -m 1 -v '^[[:space:]]*$' "$J/spec.md" | sed -E 's/^#+[[:space:]]*//')
    issue=$({ cat "$J/spec.md"; check_section; } | gh issue create -R "$repo" --title "$title" --body-file - | tail -n 1)
    [[ $issue == https://github.com/*/issues/* ]] \
      || { echo refused > "$J/state"; log "refused: could not open the spec issue"; exit 1; }
    log "opened spec issue $issue"
  elif check_section | gh issue comment "$issue" --body-file - >/dev/null; then
    log "posted the acceptance check on $issue"
  else
    echo refused > "$J/state"; log "refused: could not post the acceptance check on $issue"; exit 1
  fi
  jq -n --arg repo "$repo" --arg clone_url "$clone_url" --arg base "$base" --arg branch "$branch" \
    --arg issue "$issue" --arg credentials "$cred" \
    '{repo:$repo, clone_url:$clone_url, base:$base, branch:$branch, issue:$issue, credentials:$credentials}' > "$J/job.json"
  echo new > "$J/state"
  echo "$id"
}

case ${1:-} in
  new) shift; cmd_new "$@" ;;
  start|resume) cmd_start "${2:?usage: job.sh $1 <job>}" ;;
  run) cmd_run "${2:?usage: job.sh run <job>}" ;;
  status) cmd_status ${2:+"$2"} ;;
  *) usage ;;
esac
exit   # bash reads a script as it runs it: nothing past this line runs, so editing this file under a live driver is safe
