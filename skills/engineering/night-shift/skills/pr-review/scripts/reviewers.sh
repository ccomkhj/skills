#!/usr/bin/env bash
# Which reviewers really ran in a pr-review session, read from disk: the session once credited reviewers it never started.
#
#   reviewers.sh <run dir>
#
# Pre:  <run dir>/session holds the session id. Every reviewer has reported: one still running reads as failed.
#       A reviewer is a subagent whose description is exactly "reviewer: <name>".
# Post: exit 0 = stdout is one JSON array, [{name, status, why}], in the order classifier, standards, spec.
#       status is finished, failed, skipped or unknown. why is absent when finished.
#       Any other exit = the reason is on stderr and stdout is empty.
# The records are internal to Claude Code (seen in 2.1.358) and may change, so what can't be read is unknown, never finished.
set -euo pipefail
shopt -s nullglob

run=${1:?usage: reviewers.sh <run dir>}
sid=$(cat "$run/session")
[[ -n $sid ]] || { echo "reviewers.sh: $run/session is empty" >&2; exit 1; }

# One line per record: the record, or null when it is unreadable.
for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$sid"/subagents/*.meta.json; do
  jq -Rsc '(try fromjson catch null) | if type == "object" and (.description | type) == "string" then . else null end' "$f" 2>/dev/null || echo null
done | jq -s '
  . as $records
  | ["classifier", "standards", "spec"]
  | map(. as $name
      | [$records[] | select(. != null and .description == "reviewer: \($name)")] as $matches
      | {name: $name} +
        if any($matches[]; .finished == true) then {status: "finished"}
        elif ($matches | length) > 0 then {status: "failed", why: "started, but nothing records that it finished"}
        elif ($records | length) > 0 and all($records[]; . != null) then {status: "skipped", why: "no subagent was started"}
        else {status: "unknown", why: "Claude Code\u0027s subagent records are missing or unreadable"} end)'
