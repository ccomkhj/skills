#!/usr/bin/env bash
# Drives pr-review's reviewers.sh on fixture subagent records, and checks which reviewers it says ran.
#
#   skills/engineering/night-shift/tests/reviewers_test.sh
set -uo pipefail

REVIEWERS=$(cd "$(dirname "$0")/../skills/pr-review/scripts" && pwd)/reviewers.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLAUDE_CONFIG_DIR="$T/claude config"

SID=11111111-2222-3333-4444-555555555555
dir=$T/run; mkdir -p "$dir"; echo "$SID" > "$dir/session"
records=$CLAUDE_CONFIG_DIR/projects/-some-checkout/$SID/subagents
n=0
fresh() { rm -rf "$CLAUDE_CONFIG_DIR"; mkdir -p "$records"; }
raw() { n=$((n + 1)); printf '%s' "$1" > "$records/agent-$n.meta.json"; }
record() { raw "{\"agentType\": \"general-purpose\", \"description\": \"$1\"${2:+, \"finished\": $2}}"; }
run() { "$REVIEWERS" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
line() { jq -r --arg n "$1" '.[] | select(.name == $n) | "\(.status)|\(.why // "-")"' "$T/out" 2>/dev/null; }

fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; sed 's/^/      /' "$T/out" "$T/err"; fails=$((fails + 1)); fi; }

FINISHED="finished|-"
FAILED="failed|started, but nothing records that it finished"
SKIPPED="skipped|no subagent was started"
UNKNOWN="unknown|Claude Code's subagent records are missing or unreadable"
all_unknown() { [ "$(line classifier) $(line standards) $(line spec)" = "$UNKNOWN $UNKNOWN $UNKNOWN" ]; }

echo "== dag_repo #494: only the classifier was started"
fresh; record "reviewer: classifier" true; run "$dir"
expect "exit 0" [ "$rc" = 0 ]
expect "classifier finished" [ "$(line classifier)" = "$FINISHED" ]
expect "standards skipped" [ "$(line standards)" = "$SKIPPED" ]
expect "spec skipped" [ "$(line spec)" = "$SKIPPED" ]

echo "== every reviewer finished"
fresh; record "reviewer: spec" true; record "reviewer: standards" true; record "reviewer: classifier" true; run "$dir"
expect "one array, in a fixed order, without why" [ "$(jq -c . "$T/out")" = '[{"name":"classifier","status":"finished"},{"name":"standards","status":"finished"},{"name":"spec","status":"finished"}]' ]

echo "== a reviewer that started but has no finished record"
fresh; record "reviewer: classifier"; record "reviewer: standards" false; record "reviewer: spec" '"true"'; run "$dir"
expect "finished absent is failed" [ "$(line classifier)" = "$FAILED" ]
expect "finished false is failed" [ "$(line standards)" = "$FAILED" ]
expect "finished as a string is failed" [ "$(line spec)" = "$FAILED" ]

echo "== a failed attempt and a finished retry, in either order"
fresh; record "reviewer: classifier"; record "reviewer: classifier" true; record "reviewer: spec" true; record "reviewer: spec"; run "$dir"
expect "failed, then finished is finished" [ "$(line classifier)" = "$FINISHED" ]
expect "finished, then failed is finished" [ "$(line spec)" = "$FINISHED" ]

echo "== other subagents are not reviewers"
fresh; record "client simulation" true; record "Standards review of diff" true; record "reviewer: classifier 2" true; record "Reviewer: spec" true; run "$dir"
expect "classifier skipped" [ "$(line classifier)" = "$SKIPPED" ]
expect "standards skipped" [ "$(line standards)" = "$SKIPPED" ]
expect "spec skipped" [ "$(line spec)" = "$SKIPPED" ]

for bad in '{"description": "revi' '' '[]' '{"finished": true}' '{"description": 1}'; do
  echo "== an unreadable record beside readable ones: '$bad'"
  fresh; raw "$bad"; record "reviewer: classifier" true; record "reviewer: standards"; raw "$bad"; run "$dir"
  expect "exit 0" [ "$rc" = 0 ]
  expect "a readable finished match still counts" [ "$(line classifier)" = "$FINISHED" ]
  expect "a readable unfinished match still counts" [ "$(line standards)" = "$FAILED" ]
  expect "no match is unknown, not skipped" [ "$(line spec)" = "$UNKNOWN" ]
done

echo "== a record that can't be opened"
fresh; record "reviewer: classifier" true; ln -s "$T/gone" "$records/agent-gone.meta.json"; run "$dir"
expect "a readable finished match still counts" [ "$(line classifier)" = "$FINISHED" ]
expect "no match is unknown, not skipped" [ "$(line spec)" = "$UNKNOWN" ]

echo "== no records"
fresh; run "$dir"
expect "an empty folder is unknown for all three" all_unknown
rm -rf "$CLAUDE_CONFIG_DIR"; run "$dir"
expect "exit 0" [ "$rc" = 0 ]
expect "no folder is unknown for all three" all_unknown
fresh; other=$CLAUDE_CONFIG_DIR/projects/-some-checkout/another-session/subagents; mkdir -p "$other"
echo '{"description": "reviewer: classifier", "finished": true}' > "$other/agent-1.meta.json"; run "$dir"
expect "another session's records don't count" all_unknown

echo "== records are found under ~/.claude by default"
fresh; record "reviewer: classifier" true; mkdir -p "$T/home"; mv "$CLAUDE_CONFIG_DIR" "$T/home/.claude"
env -u CLAUDE_CONFIG_DIR HOME="$T/home" "$REVIEWERS" "$dir" > "$T/out" 2> "$T/err"
expect "classifier finished" [ "$(line classifier)" = "$FINISHED" ]

echo "== a broken call says why on stderr and prints no list"
refused() { [ "$rc" != 0 ] && [ ! -s "$T/out" ] && [ -s "$T/err" ]; }
run;                                             expect "no argument" refused
mkdir -p "$T/empty"; run "$T/empty";             expect "no session file" refused
: > "$T/empty/session"; run "$T/empty";          expect "an empty session file" refused

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
