#!/usr/bin/env bash
# Drives pr-review's run.sh with a stub gh, claude and gate on a local repo, and checks what it leaves on disk.
#
#   skills/engineering/night-shift/tests/run_test.sh
set -uo pipefail

RUN=$(cd "$(dirname "$0")/../skills/pr-review/scripts" && pwd)/run.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
export T PATH=$T/bin:$PATH PR_REVIEW_HOME=$T/reviews PR_REVIEW_CI_GRACE=0 PR_REVIEW_CI_TIMEOUT=20 PR_REVIEW_CI_POLL=1 PR_REVIEW_GATE=$T/bin/gate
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
    if [[ $* == *baseRefOid* ]]; then echo "$h $B"; elif [[ $* == *headRefOid* ]]; then echo "$h"; else echo "https://github.com/o/r/pull/7 7 main"; fi ;;
  "pr checks") b=$(cat "$T/ci" 2>/dev/null || echo pass); echo "[{\"name\": \"test\", \"bucket\": \"$b\"}]" ;;
  "repo clone") git clone -q --no-checkout "$T/origin" "$4" ;;
  api*) [[ $* == *issues/7/comments* && -f $T/receipt ]] && echo RECEIPT; true ;;
esac
EOF
# The session: leaves a second checkout, a probe directory and a note in the run dir, and posts its receipt unless told to fail.
cat > "$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
dir=$(dirname "$PWD")
mkdir -p "$dir/base/node_modules/x" "$dir/probe"; echo n > "$dir/candidates.md"
echo "$CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS" > "$T/ceiling"
[[ -f $T/fail ]] && exit 1
# Like the real one: reviews at once, decides once ci.json is there.
if [[ -f $T/waits ]]; then
  echo $$ >> "$T/sessions"
  until [[ -f $dir/ci.json ]]; do sleep 0.1; done
  cp "$dir/ci.json" "$T/ci_seen"
fi
touch "$T/receipt"
EOF
cat > "$T/bin/gate" <<'EOF'
#!/usr/bin/env bash
[[ $4 == --pre ]] && echo '{}' > "$3/eligibility.json" || echo '{"class": "review-required", "merged": false}' > "$3/gate.json"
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
expect "the checkout is still there" [ -d "$dir/src" ]

echo "== a finished run keeps files and removes every directory, the reviewer's own copies included"
old=$PR_REVIEW_HOME/github.com_o_r_1_aaaaaaaaaaaa new=$PR_REVIEW_HOME/github.com_o_r_2_bbbbbbbbbbbb
mkdir -p "$old/src" "$new/src"; echo failed > "$old/state"; touch -t 202001010000 "$old/src"
rm "$T/fail"; run; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "state done" [ "$(cat "$dir/state")" = done ]
expect "no directory left" [ "$(dirs)" = 0 ]
expect "the notes and the gate's decision stay" [ -f "$dir/candidates.md" -a -f "$dir/gate.json" ]

echo "== checkouts abandoned over a week ago are removed, recent ones are not"
expect "the old checkout is gone" [ ! -d "$old/src" ]
expect "its record stays" [ -f "$old/state" ]
expect "a recent checkout stays" [ -d "$new/src" ]

# Wait up to 15 s for a condition, so a slow machine does not fail the test.
until_true() { local i; for ((i = 0; i < 150; i++)); do "$@" && return 0; sleep 0.1; done; return 1; }
sessions() { [ "$(grep -c . "$T/sessions" 2>/dev/null)" = "$1" ]; }
stopped() { ! kill -0 "$1" 2>/dev/null; }

echo "== the review starts while CI runs, and decides on the finished result"
expect "the session may outlive its background agents" [ "$(cat "$T/ceiling")" = 0 ]
touch "$T/waits"; rm -f "$T/receipt"; echo pending > "$T/ci"
run --force & pid=$!
expect "the session runs while CI is pending" until_true sessions 1
sleep 2
expect "no CI result and no receipt yet" [ ! -f "$dir/ci.json" -a ! -f "$T/receipt" ]
echo fail > "$T/ci"; wait "$pid"; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "the session saw the final, red result" [ "$(jq -r '"\(.settled) \(.checks[0].bucket)"' "$T/ci_seen")" = "true fail" ]

echo "== CI that never finishes releases the verdict as unsettled"
rm -f "$T/receipt"; echo pending > "$T/ci"
PR_REVIEW_CI_TIMEOUT=1 run --force; rc=$?
expect "exit 0" [ "$rc" = 0 ]
expect "settled is false" [ "$(jq -r '"\(.settled) \(.checks[0].bucket)"' "$T/ci_seen")" = "false pending" ]

echo "== a push while CI runs stops the review and starts one on the new head"
git -C "$T/origin" checkout -q --detach "$H"; git -C "$T/origin" commit -q --allow-empty -m fix; H2=$(git -C "$T/origin" rev-parse HEAD)
rm -f "$T/receipt" "$T/sessions"
run --force & pid=$!
until_true sessions 1; first=$(cat "$T/sessions")
git -C "$T/origin" update-ref refs/pull/7/head "$H2"; echo "$H2" > "$T/head"
expect "a second session starts" until_true sessions 2
expect "the first one is gone" stopped "$first"
echo pass > "$T/ci"; wait "$pid"; rc=$?
dir2=$PR_REVIEW_HOME/github.com_o_r_7_${H2:0:12}
expect "exit 0" [ "$rc" = 0 ]
expect "the old head is superseded, without its checkout" [ "$(cat "$dir/state") $(dirs)" = "superseded 0" ]
expect "the new head is done" [ "$(cat "$dir2/state")" = done ]

echo "== stopping the runner stops its session"
rm -f "$T/receipt" "$T/sessions"; echo pending > "$T/ci"
"$RUN" --force https://github.com/o/r/pull/7 > "$T/out" 2>&1 & pid=$!
until_true sessions 1; kill "$pid"; wait "$pid" 2>/dev/null
expect "no session is left" until_true stopped "$(cat "$T/sessions")"

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
