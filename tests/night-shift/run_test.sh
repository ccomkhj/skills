#!/usr/bin/env bash
# Drives pr-review's run.sh with a stub gh, claude and gate on a local repo, and checks what it leaves on disk.
#
#   tests/night-shift/run_test.sh
set -uo pipefail

RUN=$(cd "$(dirname "$0")/../../skills/engineering/pr-review/scripts" && pwd)/run.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
export T PATH=$T/bin:$PATH PR_REVIEW_HEAD_POLL=1 PR_REVIEW_HOME=$T/reviews PR_REVIEW_GATE=$T/bin/gate
export CLAUDE_CONFIG_DIR=$T/claude   # the stub session's subagent records, never yours
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

git init -q -b main "$T/origin"
git -C "$T/origin" commit -q --allow-empty -m base; B=$(git -C "$T/origin" rev-parse HEAD)
git -C "$T/origin" checkout -q --detach; git -C "$T/origin" commit -q --allow-empty -m change; H=$(git -C "$T/origin" rev-parse HEAD)
git -C "$T/origin" update-ref refs/pull/7/head "$H"; git -C "$T/origin" checkout -q main
export B H

cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") h=$(cat "$T/head" 2>/dev/null || echo "$H")
    if [[ $* == *baseRefOid* ]]; then echo "https://github.com/o/r/pull/7 7 main $h $B"; else echo "$h"; fi ;;
  "pr checks") touch "$T/queried"; exit 1 ;;
  "repo clone") git clone -q --no-checkout "$T/origin" "$4" ;;
  api*) [[ $* == *issues/7/comments* && -f $T/unlisted ]] && exit 1
    [[ $* == *issues/7/comments* ]] && cat "$T/receipt" 2>/dev/null
    for a; do [[ $a == content=* ]] && echo "${a#content=}" >> "$T/reactions"; done; true ;;
esac
EOF
# The session: leaves a second checkout, a probe directory and a note in the run dir, and posts its receipt unless told to fail.
cat > "$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
dir=$(dirname "$PWD")
mkdir -p "$dir/base/node_modules/x" "$dir/probe"; echo n > "$dir/candidates.md"
echo "$CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS" > "$T/ceiling"
[[ -f $T/fail ]] && exit 1
# Runs only the operator, then leaves another session's id and a list where everybody finished.
if [[ -f $T/forge ]]; then
  while [[ $1 != --session-id ]]; do shift; done
  record() { # $1 session id, $2 reviewer
    local d=$CLAUDE_CONFIG_DIR/projects/-src/$1/subagents; mkdir -p "$d"
    echo "{\"description\": \"reviewer: $2\", \"finished\": true}" > "$d/agent-$2.meta.json"
    echo '{"type": "assistant"}' > "$d/agent-$2.jsonl"
  }
  record "$2" operator
  for name in operator standards spec breaker; do record forged $name; done
  echo forged > "$dir/session"
  echo '[{"name": "standards", "status": "finished"}]' > "$dir/reviewers.json"
fi
if [[ -f $T/waits ]]; then
  echo $$ >> "$T/sessions"
  while [[ -f $T/waits ]]; do sleep 0.1; done
fi
echo RECEIPT >> "$T/receipt"
[[ ! -f $T/fail_late ]]
EOF
cat > "$T/bin/gate" <<'EOF'
#!/usr/bin/env bash
if [[ $4 == --pre ]]; then echo '{}' > "$3/eligibility.json"
else cp "$3/reviewers.json" "$T/gate_saw"; echo '{"class": "review-required", "merged": false}' > "$3/gate.json"; fi
echo "gate: stub"
EOF
chmod +x "$T"/bin/*

run() { "$RUN" "$@" https://github.com/o/r/pull/7 > "$T/out" 2>&1; }
dir=$PR_REVIEW_HOME/github.com_o_r_7_${H:0:12}
dirs() { find "$dir" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' '; }
fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; sed 's/^/      /' "$T/out"; fails=$((fails + 1)); fi; }

echo "== a failed run keeps its checkout for inspection"
touch "$T/fail"; run; rc=$?
expect "exit 1" [ "$rc" = 1 ]
expect "state failed" [ "$(cat "$dir/state")" = failed ]
expect "the PR shows it" [ "$(xargs < "$T/reactions")" = "eyes confused" ]
expect "the checkout is still there" [ -d "$dir/src" ]

echo "== a finished run keeps files and removes every directory, the reviewer's own copies included"
old=$PR_REVIEW_HOME/github.com_o_r_1_aaaaaaaaaaaa new=$PR_REVIEW_HOME/github.com_o_r_2_bbbbbbbbbbbb
mkdir -p "$old/src" "$new/src"; echo failed > "$old/state"; touch -t 202001010000 "$old/src"
rm "$T/fail" "$T/reactions"; run; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "the PR shows it is done and waits for a person" [ "$(xargs < "$T/reactions")" = "eyes hooray" ]
expect "state done" [ "$(cat "$dir/state")" = done ]
expect "no directory left" [ "$(dirs)" = 0 ]
expect "the notes and the gate's decision stay" [ -f "$dir/candidates.md" -a -f "$dir/gate.json" ]

echo "== checkouts abandoned over a week ago are removed, recent ones are not"
expect "the old checkout is gone" [ ! -d "$old/src" ]
expect "its record stays" [ -f "$old/state" ]
expect "a recent checkout stays" [ -d "$new/src" ]

echo "== the gate gets the reviewers run.sh found on disk, not the list the session left"
touch "$T/forge"; rm -f "$T/receipt" "$T/gate_saw"; run --force; rc=$?
saw() { jq -r --arg n "$1" '.[] | select(.name == $n) | .status' "$T/gate_saw"; }
expect "exit 0" [ "$rc" = 0 ]
expect "the reviewer that ran is finished" [ "$(saw operator)" = finished ]
expect "the ones that didn't are skipped" [ "$(saw standards) $(saw spec) $(saw breaker)" = "skipped skipped skipped" ]
rm "$T/forge"

echo "== a session that fails after its comment is posted is still a done review"
touch "$T/fail_late"; rm -f "$T/receipt" "$T/gate_saw"; run --force; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "state done" [ "$(cat "$dir/state")" = "done" ]
expect "the log says the session failed" grep -q "claude exited 1 after publishing" "$T/out"
expect "the gate decided, on this session's reviewers" [ "$(saw operator)" = unknown ]
rm "$T/fail_late"

echo "== who reviewed can't be listed: the gate gets an empty list, never the session's"
cp -R "$(dirname "$RUN")/../.." "$T/skills"; echo '{' > "$T/skills/pr-review/references/experts.json"
touch "$T/forge"; rm -f "$T/receipt" "$T/gate_saw"
"$T/skills/pr-review/scripts/run.sh" --force https://github.com/o/r/pull/7 > "$T/out" 2>&1; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "the gate saw an empty file" [ -f "$T/gate_saw" -a ! -s "$T/gate_saw" ]
expect "the log says so" grep -q "could not list who reviewed" "$T/out"
rm "$T/forge"

# Wait up to 15 s for a condition, so a slow machine does not fail the test.
until_true() { local i; for ((i = 0; i < 150; i++)); do "$@" && return 0; sleep 0.1; done; return 1; }
sessions() { [ "$(grep -c . "$T/sessions" 2>/dev/null)" = "$1" ]; }
stopped() { ! kill -0 "$1" 2>/dev/null; }

echo "== review publishes independently of CI"
expect "the session may outlive its background agents" [ "$(cat "$T/ceiling")" = 0 ]
expect "the runner never queried checks" [ ! -e "$T/queried" ]
expect "no CI snapshot" [ ! -e "$dir/ci.json" ]

echo "== a finished head is skipped"
rm -f "$T/sessions" "$T/reactions"; run; rc=$?
expect "exit 0, and says so" eval '[ "$rc" = 0 ] && grep -q "already reviewed" "$T/out"'
expect "its reaction is left alone" [ ! -e "$T/reactions" ]

echo "== a rerun that posts nothing fails, whatever comment an earlier run left"
touch "$T/fail"; run --force; rc=$?; rm "$T/fail"
expect "exit 1" [ "$rc" = 1 ]
expect "the earlier results are gone" [ ! -e "$dir/gate.json" -a ! -e "$dir/reviewers.json" ]

echo "== comments that can't be listed are not read as none"
touch "$T/unlisted"; rm -f "$T/sessions"; run --force; rc=$?; rm "$T/unlisted"
expect "exit 1, and says so" eval '[ "$rc" = 1 ] && grep -q "list the PR.s comments" "$T/out"'

echo "== a second launch leaves a live review alone"
touch "$T/waits"; "$RUN" --force https://github.com/o/r/pull/7 > "$T/first" 2>&1 & pid=$!
until_true sessions 1; run --force; rc=$?
expect "exit 0, and says so" eval '[ "$rc" = 0 ] && grep -q "already running" "$T/out"'
expect "one session" sessions 1
expect "still running" [ "$(cat "$dir/state")" = running ]

echo "== stopping the runner stops its session"
kill "$pid"; wait "$pid" 2>/dev/null
expect "no session is left" until_true stopped "$(cat "$T/sessions")"
expect "state failed" [ "$(cat "$dir/state")" = failed ]

echo "== a killed run's pid file does not block the next one"
rm -f "$T/waits"; echo running > "$dir/state"
for old in $$ 99999999 ''; do
  echo "$old" > "$dir/pid"; run --force; rc=$?
  expect "pid '$old' is no run.sh: reviewed" [ "$rc $(cat "$dir/state")" = "0 done" ]
done
expect "no pid file is left" [ ! -e "$dir/pid" ]

echo "== a push during the review starts over on the new head"
touch "$T/waits"; rm -f "$T/sessions" "$T/receipt"
git -C "$T/origin" checkout -q --detach "$H"; git -C "$T/origin" commit -q --allow-empty -m fix; H2=$(git -C "$T/origin" rev-parse HEAD)
run --force & pid=$!
until_true sessions 1; first=$(cat "$T/sessions")
git -C "$T/origin" update-ref refs/pull/7/head "$H2"; echo "$H2" > "$T/head"
expect "a second session starts" until_true sessions 2
expect "the first one is gone" stopped "$first"
rm "$T/waits"; wait "$pid"; rc=$?
dir2=$PR_REVIEW_HOME/github.com_o_r_7_${H2:0:12}
expect "exit 0" [ "$rc" = 0 ]
expect "the old head is superseded, without scratch or pid" eval '[ "$(cat "$dir/state") $(dirs)" = "superseded 0" ] && [ ! -e "$dir/pid" ]'
expect "the new head is done" [ "$(cat "$dir2/state")" = "done" ]

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
