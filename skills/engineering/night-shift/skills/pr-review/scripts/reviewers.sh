#!/usr/bin/env bash
# Which reviewers really ran in a pr-review session, read from disk: the session once credited reviewers it never started.
#
#   reviewers.sh <run dir> [<session id>]
#
# Pre:  the session id is given, or <run dir>/session holds it. The session can rewrite that file, so a caller that
#       doesn't trust the session passes the id. ../references/experts.json names the reviewers.
#       Every reviewer has reported: one still running reads as failed.
#       A reviewer is a subagent whose description is exactly "reviewer: <name>".
# Post: exit 0 = stdout is one JSON array, [{name, status, why}], in experts.json's order: always, then experts.
#       status is finished, failed, skipped or unknown. why is absent when finished, and on a skipped expert:
#       leaving one out is the session's choice, so the session has to say why.
#       Any other exit = the reason is on stderr and stdout is empty.
# The records are internal to Claude Code (seen in 2.1.358) and may change, so what can't be read is unknown, never finished.
set -euo pipefail
shopt -s nullglob

run=${1:?usage: reviewers.sh <run dir> [<session id>]}
sid=${2-$(cat "$run/session")}
[[ -n $sid ]] || { echo "reviewers.sh: the session id is empty" >&2; exit 1; }
experts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/../references/experts.json
names=$(jq -ec 'select((.always | type == "array" and length > 0 and all(type == "string"))
    and (.experts | type == "array" and all(type == "object" and (.name | type == "string"))))
  | [(.always[] | {name: ., expert: false}), (.experts[] | {name, expert: true})]' "$experts") \
  || { echo "reviewers.sh: $experts does not name the reviewers" >&2; exit 1; }

# One line per record, null when it is unreadable. `end` is how the transcript beside it ends: a subagent that died on an
# API error is recorded as finished too, and only its last row tells. An error row before that is a retry that recovered.
for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$sid"/subagents/*.meta.json; do
  end=$({ tail -n 1 "${f%.meta.json}.jsonl" 2>/dev/null || true; } | jq -Rsr '(try fromjson catch null)
    | if type != "object" then "unreadable" elif .isApiErrorMessage == true then "error" else "ok" end')
  jq -Rsc --arg end "$end" '(try fromjson catch null)
    | if type == "object" and (.description | type) == "string" then . + {end: $end} else null end' "$f" 2>/dev/null || echo null
done | jq -s --argjson names "$names" '
  . as $records
  | $names
  | map(.name as $name | .expert as $expert
      | [$records[] | select(. != null and .description == "reviewer: \($name)")] as $matches
      | {name: $name} +
        if any($matches[]; .finished == true and .end == "ok") then {status: "finished"}
        elif any($matches[]; .finished == true and .end == "unreadable") then {status: "unknown", why: "recorded as finished, but its transcript can\u0027t be read"}
        elif any($matches[]; .end == "error") then {status: "failed", why: "ended on an API error"}
        elif ($matches | length) > 0 then {status: "failed", why: "started, but nothing records that it finished"}
        elif ($records | length) > 0 and all($records[]; . != null) then {status: "skipped"} + (if $expert then {} else {why: "no subagent was started"} end)
        else {status: "unknown", why: "Claude Code\u0027s subagent records are missing or unreadable"} end)'
