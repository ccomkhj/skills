#!/usr/bin/env bash
# Drives pr-review's run.sh with a stub gh, claude and gate on a local repo, and checks what it leaves on disk.
#
#   night-shift/tests/run_test.sh
set -uo pipefail

RUN=$(cd "$(dirname "$0")/../skills/pr-review/scripts" && pwd)/run.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
export T PATH=$T/bin:$PATH PR_REVIEW_HOME=$T/reviews PR_REVIEW_CI_GRACE=0 PR_REVIEW_CI_TIMEOUT=0 PR_REVIEW_GATE=$T/bin/gate
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

git init -q -b main "$T/origin"
git -C "$T/origin" commit -q --allow-empty -m base; B=$(git -C "$T/origin" rev-parse HEAD)
git -C "$T/origin" checkout -q --detach; git -C "$T/origin" commit -q --allow-empty -m change; H=$(git -C "$T/origin" rev-parse HEAD)
git -C "$T/origin" update-ref refs/pull/7/head "$H"; git -C "$T/origin" checkout -q main
export B H

cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") [[ $* == *headRefOid* ]] && echo "$H $B" || echo "https://github.com/o/r/pull/7 7 main" ;;
  "pr checks") echo 0 ;;
  "repo clone") git clone -q --no-checkout "$T/origin" "$4" ;;
  api*) [[ $* == *issues/7/comments* && -f $T/receipt ]] && echo RECEIPT; true ;;
esac
EOF
# The session: leaves a second checkout, a probe directory and a note in the run dir, and posts its receipt unless told to fail.
cat > "$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
dir=$(dirname "$PWD")
mkdir -p "$dir/base/node_modules/x" "$dir/probe"; echo n > "$dir/candidates.md"
[[ -f $T/fail ]] || touch "$T/receipt"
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

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
