#!/usr/bin/env bash
# Drives job.sh new/run/start against stub gh, claude, Keychain, power and pr-review, and checks what an
# owner can observe: the state file, result.md, the issue comment, and which sessions and reviews ran.
#
#   night-shift/tests/job_test.sh
set -uo pipefail

JOB=$(cd "$(dirname "$0")/../skills/night-submit/scripts" && pwd)/job.sh
STUB=$(mktemp -d); trap 'rm -rf "$STUB"' EXIT
mkdir -p "$STUB/bin" "$STUB/home" "$STUB/prs" "$STUB/comments"
export STUB HOME=$STUB/home PATH=$STUB/bin:$PATH
export NIGHT_SHIFT_HOME=$STUB/jobs PR_REVIEW_HOME=$STUB/reviews NIGHT_SHIFT_REVIEW=$STUB/bin/review-run
export NIGHT_SHIFT_BACKOFF=0 NIGHT_SHIFT_BACKOFF_MAX=0 NIGHT_SHIFT_DEADLINE=30   # the deadline only guards against a hang

# "GitHub": o/r is a local bare repo; https://github.com/o/r.git resolves to it.
git config --global user.name test; git config --global user.email test@example.com
git config --global init.defaultBranch main
git config --global url."$STUB/origin.git".insteadOf https://github.com/o/r.git
git init -q "$STUB/seed" && git -C "$STUB/seed" commit -q --allow-empty -m base
git clone -q --bare "$STUB/seed" "$STUB/origin.git"
printf '# Add done.txt\n' > "$STUB/spec.md"
printf '#!/bin/sh\ntest -f "$1/done.txt"\n' > "$STUB/check.sh"; chmod +x "$STUB/check.sh"

cat > "$STUB/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB/calls"
case "$1 $2" in
  "repo view") echo "main WRITE" ;;
  "api "*) echo true ;;
  "issue create") cat > "$STUB/issue_body"; echo "https://github.com/o/r/issues/1" ;;
  "pr checks") echo "${STUB_FAILING:-}" ;;
  "issue view") cat "$STUB"/comments/* 2>/dev/null ;;
  "issue comment") cat > "$STUB/comments/$(ls "$STUB/comments" | wc -l | tr -d ' ')" ;;
  "pr list")
    while [[ $1 != --head ]]; do shift; done; f=$STUB/prs/${2//\//_}.json
    if [[ -f $f ]]; then jq -c --arg h "$(git -C "$STUB/origin.git" rev-parse "refs/heads/$2")" '[. + {headRefOid: $h}]' "$f"
    else echo '[]'; fi ;;
  *) echo "stub gh: unhandled: $*" >&2; exit 1 ;;
esac
EOF
# STUB_CLAUDE: pass (commit, push, open a PR linking the issue) | block (write blocked) | idle (do nothing)
cat > "$STUB/bin/claude" <<'EOF'
#!/usr/bin/env bash
while (( $# )); do case $1 in --session-id|--resume) mode=$1 sid=$2 ;; esac; shift; done
job=$(basename "$(dirname "$PWD")")
echo "claude $job $mode" >> "$STUB/calls"
transcript=$HOME/.claude/projects/stub/$sid.jsonl
if [[ $mode == --session-id ]]; then mkdir -p "${transcript%/*}"; : > "$transcript"; else [[ -f $transcript ]] || exit 1; fi
sleep "${STUB_SLEEP:-0}"
case $STUB_CLAUDE in
  pass)
    echo "$job" > done.txt && git add done.txt && git commit -qm done && git push -q origin HEAD
    b=$(git branch --show-current)
    f=$STUB/prs/${b//\//_}.json   # a resumed session finds its PR already open
    [[ -f $f ]] || jq -n --arg url "https://github.com/o/r/pull/$(( $(ls "$STUB/prs" | wc -l) + 1 ))" --arg b "$b" --argjson draft "${STUB_DRAFT:-false}" \
      --arg body "Closes ${STUB_ISSUE:-https://github.com/o/r/issues/1}" '{url: $url, branch: $b, body: $body, isDraft: $draft}' > "$f" ;;
  block) echo "needs production credentials" > ../blocked ;;
esac
EOF
# Fake pr-review run.sh: writes verdict.json where run.sh's run dir would be. STUB_VERDICT_HEAD overrides the judged head.
cat > "$STUB/bin/review-run" <<'EOF'
#!/usr/bin/env bash
url=${!#}; echo "review $url" >> "$STUB/calls"
if (( $(grep -c "review $url" "$STUB/calls") <= ${STUB_REVIEW_FAILS:-0} )); then exit 1; fi
b=$(jq -r --arg u "$url" 'select(.url == $u) | .branch' "$STUB"/prs/*.json)
head=$(git -C "$STUB/origin.git" rev-parse "refs/heads/$b")
d=$PR_REVIEW_HOME/github.com_o_r_${url##*/}_${head:0:12}; mkdir -p "$d"
jq -n --arg h "${STUB_VERDICT_HEAD:-$head}" '{head: $h, action: "Merge", stale: false, issues: [], failed_checks: []}' > "$d/verdict.json"
EOF
printf '#!/bin/sh\nexit 44\n' > "$STUB/bin/security"                       # no Keychain token
printf '#!/bin/sh\necho "Now drawing from '\''AC Power'\''"\n' > "$STUB/bin/pmset"
printf '#!/bin/sh\n' > "$STUB/bin/ioreg"                                  # lid open
chmod +x "$STUB"/bin/*
touch "$STUB/calls"

fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; fails=$((fails + 1)); fi; }
new_job() { id=$("$JOB" new https://github.com/o/r "$STUB/spec.md" "$STUB/check.sh" 2>>"$STUB/out.log"); J=$NIGHT_SHIFT_HOME/$id; mark=$(wc -l < "$STUB/calls"); }
state() { cat "$NIGHT_SHIFT_HOME/${1:-$id}/state"; }
calls() { tail -n +$((mark + 1)) "$STUB/calls" | grep -c -- "$1"; }
comments() { grep -l "night-shift:$id -->" "$STUB"/comments/* 2>/dev/null | wc -l | tr -d ' '; }
run() { "$JOB" run "$id" >>"$STUB/out.log" 2>&1; }

echo "== build, accept, review: ready"
new_job
expect "preflight passes with a red baseline" [ "$(state)" = new ]
STUB_CLAUDE=pass run
expect "state is ready" [ "$(state)" = ready ]
expect "one build session, started fresh" [ "$(calls "claude $id --session-id")" = 1 -a "$(calls "claude $id")" = 1 ]
expect "one review of the PR" [ "$(calls "review https://github.com/o/r/pull/")" = 1 ]
expect "result.md names the PR" grep -q "PR: https://github.com/o/r/pull/" "$J/result.md"
expect "one comment on the spec issue" [ "$(comments)" = 1 ]

echo "== power: a battery above half is enough"
batt() { printf '#!/bin/sh\nprintf "Now drawing from '\''Battery Power'\''\\n -InternalBattery-0\\t%s%%%%; discharging\\n"\n' "$1" > "$STUB/bin/pmset"; }
keep=$id
batt 51; new_job; expect "51% on battery passes preflight" [ "$(state)" = new ]
batt 50; new_job; expect "50% on battery is refused" grep -q "on battery at 50%" "$(ls -dt "$NIGHT_SHIFT_HOME"/*/ | head -n 1)attempts.log"
printf '#!/bin/sh\necho "Now drawing from '\''AC Power'\''"\n' > "$STUB/bin/pmset"
id=$keep J=$NIGHT_SHIFT_HOME/$id

expect "the spec issue carries the check, so the reviewer can run it" grep -qF 'test -f "$1/done.txt"' "$STUB/issue_body"
expect "result.md has no failing-checks line when none fail" [ "$(grep -c "Failing checks" "$J/result.md")" = 0 ]

echo "== rerunning run on a finished job"
snap() { { cat "$J/state" "$J/result.md" "$J/attempts.log" "$STUB/calls"; ls "$STUB/comments"; } | cksum; }
before=$(snap)
STUB_CLAUDE=pass run
expect "changes nothing" [ "$(snap)" = "$before" ]

echo "== the morning summary shows what a green verdict can hide"
new_job
printf 'ts\tdecision\nnow\tids must be strings, numbers now rejected\n' > "$J/decisions.md"
STUB_CLAUDE=pass STUB_FAILING=links run
expect "state is ready" [ "$(state)" = ready ]
expect "result.md names the failing check" grep -q "Failing checks on the PR: links" "$J/result.md"
expect "result.md carries the builder's decisions" grep -q "numbers now rejected" "$J/result.md"
expect "so does the comment on the spec issue" grep -lq "numbers now rejected" "$STUB"/comments/*

echo "== an owner's own spec issue gets the check as a comment"
n=$(ls "$STUB/comments" | wc -l | tr -d ' ')
"$JOB" new https://github.com/o/r "$STUB/spec.md" "$STUB/check.sh" --issue https://github.com/o/r/issues/7 >/dev/null 2>>"$STUB/out.log"
expect "the check is posted on it" grep -qF 'test -f "$1/done.txt"' "$STUB/comments/$n"

echo "== blocked builder: needs-human"
new_job
STUB_CLAUDE=block run
expect "state is needs-human" [ "$(state)" = needs-human ]
expect "result.md carries the builder's reason" grep -q "needs production credentials" "$J/result.md"
expect "no review ran" [ "$(calls review)" = 0 ]
expect "one comment on the spec issue" [ "$(comments)" = 1 ]
echo building > "$J/state"   # a driver killed after commenting, before it wrote the end state
STUB_CLAUDE=block run
expect "rerun after that crash ends the same, without a second comment" [ "$(state)" = needs-human -a "$(comments)" = 1 ]

echo "== a draft PR is not delivered"
new_job
STUB_CLAUDE=pass STUB_DRAFT=true NIGHT_SHIFT_MIN_RUN=0 run
expect "state is needs-human" [ "$(state)" = needs-human ]
expect "no review ran" [ "$(calls review)" = 0 ]
expect "result.md says the PR is a draft" grep -q "draft" "$J/result.md"

echo "== a PR linking another issue is not delivered"
new_job
STUB_CLAUDE=pass STUB_ISSUE=https://github.com/o/r/issues/10 NIGHT_SHIFT_MIN_RUN=0 run
expect "state is needs-human" [ "$(state)" = needs-human ]
expect "no review ran" [ "$(calls review)" = 0 ]

echo "== a review that fails once, then succeeds"
new_job
STUB_CLAUDE=pass STUB_REVIEW_FAILS=1 NIGHT_SHIFT_MIN_RUN=0 run
expect "state is ready" [ "$(state)" = ready ]
expect "two reviews ran" [ "$(calls review)" = 2 ]

echo "== a check that outlives its timeout is not a pass"
new_job
printf '#!/bin/sh\ntrap "exit 0" TERM\nsleep 30 &\nwait\n' > "$STUB/slow.sh"; chmod +x "$STUB/slow.sh"
chmod u+w "$J/check.sh"; cp "$STUB/slow.sh" "$J/check.sh"
STUB_CLAUDE=pass NIGHT_SHIFT_CHECK_TIMEOUT=1 NIGHT_SHIFT_MIN_RUN=0 run
expect "state is needs-human" [ "$(state)" = needs-human ]
expect "no review ran" [ "$(calls review)" = 0 ]

echo "== verdict for another head is not trusted"
new_job
STUB_CLAUDE=pass STUB_VERDICT_HEAD=0000000000000000000000000000000000000000 NIGHT_SHIFT_MIN_RUN=0 run
expect "state is not ready" [ "$(state)" = needs-human ]
expect "the review was retried, then gave up" [ "$(calls review)" = 2 ]
expect "the log says why" grep -q "not trusted" "$J/attempts.log"
expect "result.md blames the verdict, not the build" grep -q "no trusted verdict" "$J/result.md"

echo "== two attempts without progress abort"
new_job
STUB_CLAUDE=idle NIGHT_SHIFT_MIN_RUN=0 run
expect "state is needs-human" [ "$(state)" = needs-human ]
expect "exactly two sessions: one started, one resumed" [ "$(calls "claude $id --session-id")" = 1 -a "$(calls "claude $id --resume")" = 1 ]
expect "result.md says no progress" grep -q "No progress" "$J/result.md"

echo "== attempts under a minute only back off"
new_job
STUB_CLAUDE=idle NIGHT_SHIFT_DEADLINE=5 NIGHT_SHIFT_BACKOFF=1 NIGHT_SHIFT_BACKOFF_MAX=1 run
expect "more than two sessions ran" [ "$(calls "claude $id")" -gt 2 ]
expect "it stopped at the deadline, not for lack of progress" grep -q "Deadline" "$J/result.md"
expect "the log says they could not run" grep -q "could not run" "$J/attempts.log"

echo "== one job at a time"
new_job; first=$id
STUB_CLAUDE=idle STUB_SLEEP=6 NIGHT_SHIFT_MIN_RUN=0 NIGHT_SHIFT_MAX_ATTEMPTS=1 "$JOB" start "$first" >>"$STUB/out.log" 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do "$JOB" status "$first" | grep "driver pid" >/dev/null && break; sleep 0.5; done
expect "the first job's driver runs" grep -q "driver pid" <<<"$("$JOB" status "$first")"
new_job; second=$id
out=$("$JOB" start "$second" 2>&1); rc=$?
expect "a second start is refused" [ "$rc" = 1 ]
expect "the refusal names the running job" grep -q "$first is running" <<<"$out"
for _ in $(seq 40); do [ "$(state "$first")" = needs-human ] && break; sleep 0.5; done
expect "the first job still ends" [ "$(state "$first")" = needs-human ]
expect "the second job never started" [ "$(state "$second")" = new -a "$(calls "claude $second")" = 0 ]

echo
if (( fails )); then echo "$fails failed (driver output: $STUB/out.log)"; trap - EXIT; exit 1; fi
echo "all passed"
