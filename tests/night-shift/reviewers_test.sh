#!/usr/bin/env bash
# Drives pr-review's reviewers.sh on fixture subagent records, and checks which reviewers it says ran.
#
#   tests/night-shift/reviewers_test.sh
set -uo pipefail

REVIEWERS=$(cd "$(dirname "$0")/../../skills/engineering/pr-review/scripts" && pwd)/reviewers.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLAUDE_CONFIG_DIR="$T/claude config"

SID=11111111-2222-3333-4444-555555555555
dir=$T/run; mkdir -p "$dir"; echo "$SID" > "$dir/session"
records=$CLAUDE_CONFIG_DIR/projects/-some-checkout/$SID/subagents
n=0
fresh() { rm -rf "$CLAUDE_CONFIG_DIR"; mkdir -p "$records"; }
raw() { n=$((n + 1)); printf '%s' "$1" > "$records/agent-$n.meta.json"; }
# A record and its transcript, which ends normally unless $3 gives its last rows.
OK_ROW='{"type": "assistant", "message": {"stop_reason": "end_turn"}}' ERROR_ROW='{"type": "assistant", "isApiErrorMessage": true}'
record() {
  raw "{\"agentType\": \"general-purpose\", \"description\": \"$1\"${2:+, \"finished\": $2}}"
  printf '%s\n' '{"type": "user"}' "${3:-$OK_ROW}" > "$records/agent-$n.jsonl"
}
run() { "$REVIEWERS" "$@" > "$T/out" 2> "$T/err"; rc=$?; }
line() { jq -r --arg n "$1" '.[] | select(.name == $n) | "\(.status)|\(.why // "-")"' "$T/out" 2>/dev/null; }

fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; sed 's/^/      /' "$T/out" "$T/err"; fails=$((fails + 1)); fi; }

FINISHED="finished|-"
FAILED="failed|started, but nothing records that it finished"
SKIPPED="skipped|-"
UNKNOWN="unknown|Claude Code's subagent records are missing or unreadable"
all_unknown() { [ "$(line operator) $(line standards) $(line spec) $(line breaker)" = "$UNKNOWN $UNKNOWN $UNKNOWN $UNKNOWN" ]; }
# A copy of the skill, so a test can give it another experts.json.
copy=$T/skill; mkdir -p "$copy/scripts" "$copy/references"; cp "$REVIEWERS" "$copy/scripts/"
run_with() { printf '%s' "$1" > "$copy/references/experts.json"; "$copy/scripts/reviewers.sh" "$dir" > "$T/out" 2> "$T/err"; rc=$?; }

echo "== dag_repo #494: only one reviewer was started"
fresh; record "reviewer: operator" true; run "$dir"
expect "exit 0" [ "$rc" = 0 ]
expect "operator finished" [ "$(line operator)" = "$FINISHED" ]
expect "standards skipped" [ "$(line standards)" = "$SKIPPED" ]
expect "spec skipped" [ "$(line spec)" = "$SKIPPED" ]

echo "== finished, failed, and skipped, which the script gives no reason for"
fresh; record "reviewer: breaker" true; run "$dir"
expect "finished" [ "$(line breaker)" = "$FINISHED" ]
fresh; record "reviewer: breaker"; run "$dir"
expect "failed, with why" [ "$(line breaker)" = "$FAILED" ]
fresh; record "reviewer: operator" true; run "$dir"
expect "skipped, without why" [ "$(jq -c '.[] | select(.name == "breaker")' "$T/out")" = '{"name":"breaker","status":"skipped"}' ]

echo "== the names come from experts.json, in its order"
fresh; record "reviewer: second" true; record "reviewer: b" true; record "reviewer: a" true; record "reviewer: first" true
run_with '{"experts": [{"name": "b"}, {"name": "a"}, {"name": "second"}, {"name": "first"}]}'
expect "one array, without why" [ "$(jq -c . "$T/out")" = '[{"name":"b","status":"finished"},{"name":"a","status":"finished"},{"name":"second","status":"finished"},{"name":"first","status":"finished"}]' ]

echo "== a given session id beats the run dir's, which the session can rewrite"
fresh; record "reviewer: operator"
forged=$CLAUDE_CONFIG_DIR/projects/-some-checkout/forged/subagents; mkdir -p "$forged"
echo '{"description": "reviewer: operator", "finished": true}' > "$forged/agent-1.meta.json"; echo "$OK_ROW" > "$forged/agent-1.jsonl"
echo forged > "$dir/session"; run "$dir"
expect "without one, the file decides" [ "$(line operator)" = "$FINISHED" ]
run "$dir" "$SID"
expect "with one, the file is ignored" [ "$(line operator)" = "$FAILED" ]
run "$dir" ""; given_empty=$rc
echo "$SID" > "$dir/session"
expect "an empty one is refused, not replaced by the file's" [ "$given_empty" != 0 -a ! -s "$T/out" ]

echo "== a reviewer that started but has no finished record"
fresh; record "reviewer: operator"; record "reviewer: standards" false; record "reviewer: spec" '"true"'; run "$dir"
expect "finished absent is failed" [ "$(line operator)" = "$FAILED" ]
expect "finished false is failed" [ "$(line standards)" = "$FAILED" ]
expect "finished as a string is failed" [ "$(line spec)" = "$FAILED" ]

echo "== a failed attempt and a finished retry, in either order"
fresh; record "reviewer: operator"; record "reviewer: operator" true; record "reviewer: spec" true; record "reviewer: spec"; run "$dir"
expect "failed, then finished is finished" [ "$(line operator)" = "$FINISHED" ]
expect "finished, then failed is finished" [ "$(line spec)" = "$FINISHED" ]

echo "== a reviewer that died on an API error is recorded as finished: its transcript tells"
DIED="failed|ended on an API error" UNREADABLE="unknown|recorded as finished, but its transcript can't be read"
fresh; record "reviewer: operator" true "$ERROR_ROW"; record "reviewer: standards" true "$ERROR_ROW"$'\n'"$OK_ROW"
record "reviewer: spec" true; rm "$records/agent-$n.jsonl"; record "reviewer: breaker" true '{"type": "assi'; run "$dir"
expect "an error as the last row is failed" [ "$(line operator)" = "$DIED" ]
expect "an error the reviewer recovered from is finished" [ "$(line standards)" = "$FINISHED" ]
expect "no transcript is unknown" [ "$(line spec)" = "$UNREADABLE" ]
expect "a cut-off last row is unknown" [ "$(line breaker)" = "$UNREADABLE" ]
fresh; record "reviewer: operator" true "$ERROR_ROW"; record "reviewer: operator" true; record "reviewer: spec" true; record "reviewer: spec" true "$ERROR_ROW"; run "$dir"
expect "died, then finished is finished" [ "$(line operator)" = "$FINISHED" ]
expect "finished, then died is finished" [ "$(line spec)" = "$FINISHED" ]

echo "== other subagents are not reviewers"
fresh; record "client simulation" true; record "Standards review of diff" true; record "reviewer: operator 2" true; record "Reviewer: spec" true; run "$dir"
expect "operator skipped" [ "$(line operator)" = "$SKIPPED" ]
expect "standards skipped" [ "$(line standards)" = "$SKIPPED" ]
expect "spec skipped" [ "$(line spec)" = "$SKIPPED" ]

for bad in '{"description": "revi' '' '[]' '{"finished": true}' '{"description": 1}'; do
  echo "== an unreadable record beside readable ones: '$bad'"
  fresh; raw "$bad"; record "reviewer: operator" true; record "reviewer: standards"; raw "$bad"; run "$dir"
  expect "exit 0" [ "$rc" = 0 ]
  expect "a readable finished match still counts" [ "$(line operator)" = "$FINISHED" ]
  expect "a readable unfinished match still counts" [ "$(line standards)" = "$FAILED" ]
  expect "no match is unknown, not skipped" [ "$(line spec)" = "$UNKNOWN" ]
done

echo "== a record that can't be opened"
fresh; record "reviewer: operator" true; ln -s "$T/gone" "$records/agent-gone.meta.json"; run "$dir"
expect "a readable finished match still counts" [ "$(line operator)" = "$FINISHED" ]
expect "no match is unknown, not skipped" [ "$(line spec)" = "$UNKNOWN" ]

echo "== no records"
fresh; run "$dir"
expect "an empty folder is unknown for all" all_unknown
rm -rf "$CLAUDE_CONFIG_DIR"; run "$dir"
expect "exit 0" [ "$rc" = 0 ]
expect "no folder is unknown for all" all_unknown
fresh; other=$CLAUDE_CONFIG_DIR/projects/-some-checkout/another-session/subagents; mkdir -p "$other"
echo '{"description": "reviewer: operator", "finished": true}' > "$other/agent-1.meta.json"; echo "$OK_ROW" > "$other/agent-1.jsonl"; run "$dir"
expect "another session's records don't count" all_unknown

echo "== records are found under ~/.claude by default"
fresh; record "reviewer: operator" true; mkdir -p "$T/home"; mv "$CLAUDE_CONFIG_DIR" "$T/home/.claude"
env -u CLAUDE_CONFIG_DIR HOME="$T/home" "$REVIEWERS" "$dir" > "$T/out" 2> "$T/err"
expect "operator finished" [ "$(line operator)" = "$FINISHED" ]

echo "== every checklist an expert names exists"
refs=$(dirname "$REVIEWERS")/../references
missing=$(jq -r '.experts[].checklist // empty' "$refs/experts.json" | while read -r f; do [ -f "$refs/$f" ] || echo "$f"; done)
expect "none is missing" [ -z "$missing" ]

echo "== a broken call says why on stderr and prints no list"
refused() { [ "$rc" != 0 ] && [ ! -s "$T/out" ] && [ -s "$T/err" ]; }
run;                                             expect "no argument" refused
mkdir -p "$T/empty"; run "$T/empty";             expect "no session file" refused
: > "$T/empty/session"; run "$T/empty";          expect "an empty session file" refused
fresh; record "reviewer: operator" true
for bad in '' 'null' '[]' '{"experts": [' '{}' '{"experts": []}' '{"experts": "a"}' '{"experts": [1]}' '{"experts": ["b"]}' '{"experts": [{}]}'; do
  run_with "$bad";                               expect "experts.json: '$bad'" refused
done
rm "$copy/references/experts.json"; "$copy/scripts/reviewers.sh" "$dir" > "$T/out" 2> "$T/err"; rc=$?
expect "no experts.json" refused

(( fails == 0 )) && echo "all passed" || { echo "$fails failed"; exit 1; }
