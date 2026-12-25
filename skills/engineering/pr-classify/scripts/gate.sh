#!/usr/bin/env bash
# The auto-merge gate: the one place that decides "auto-merge" or "review required", and the only code that merges.
#
#   gate.sh <PR URL> <head SHA> <run dir>            decide; write <run dir>/gate.json
#   gate.sh <PR URL> <head SHA> <run dir> --pre      before the review: policy, paths, size, PR state; write eligibility.json
#   gate.sh <PR URL> <head SHA> <run dir> --final    decide, record the commit status, merge when class and policy allow
#
# The PR and the judged head come from the caller's arguments, never from a file in the run dir: the review session can
# write there. Everything else is asked of GitHub at the moment of deciding: the PR's base branch, head, state, draft and
# mergeable flags, size, changed files, the checks on the head (and on the base for any that fail), the checks the base
# branch requires, and the repo policy .claude/auto-merge.json read from that live base, so a PR can't loosen its own gate.
# From the run dir it reads verdict.json, pr-review's ledger, and reviewers.json, the list of who reviewed that pr-review's
# run.sh takes from disk once the session has ended. It checks every field it relies on. Which reviewers must have
# finished comes from pr-review's experts.json beside this skill, so a reviewer that died can't pass as "found nothing".
#
# Writes {head, class, mode, merged, reasons: [{by: author|owner, kind, text}], notes: [...]}.
#   by=author: the PR's author can clear it with a commit (a fix, a test, evidence). by=owner: it needs a person.
#   kind=pending: it may clear by itself (a running check, mergeability not computed yet).
# The gate can only lower the reviewer's class, never raise it. Anything missing, malformed or unreadable is a reason.
# --final merges through the REST API pinned to the judged head (GitHub refuses if the head moved). Never an admin
# override. Exit 0 once the output file is written, 1 if it cannot be, 2 on bad usage.
set -uo pipefail

usage() { echo "usage: gate.sh <PR URL> <head SHA> <run dir> [--pre|--final]" >&2; exit 2; }
url=${1:-} head=${2:-} dir=${3:-} phase=${4:-decide}
case $phase in decide|--pre|--final) ;; *) usage ;; esac
[[ $head =~ ^[0-9a-f]{40}$ && -d $dir ]] || usage
[[ $url =~ ^https://([^/]+)/([^/]+/[^/]+)/pull/([0-9]+)$ ]] || usage
host=${BASH_REMATCH[1]} slug=${BASH_REMATCH[2]} number=${BASH_REMATCH[3]}

# Always protected: the rules the reviewer judges by and the settings its session loads, CI, secrets,
# and changes a revert does not undo. A repo's policy can add to this list, never remove from it.
DEFAULT_PROTECTED=('.github/*' '.claude/*' '*/.claude/*' 'CLAUDE.md' '*/CLAUDE.md' 'CLAUDE.local.md' '*/CLAUDE.local.md'
  'AGENTS.md' '*/AGENTS.md' 'REVIEW.md' '*/REVIEW.md' 'CODEOWNERS' '*/CODEOWNERS' '.mcp.json' '*/.mcp.json' '.gitmodules'
  '*migrations/*' '*migration/*' '.env*' '*/.env*' '*.pem' '*.key')
DEFAULT_MAX_LINES=1000
EXPERTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/../../pr-review/references/experts.json   # the sibling skill

reasons='[]' notes='[]'
add() { reasons=$(jq -c --arg by "$1" --arg kind "$2" --arg text "$3" '. + [{by: $by, kind: $kind, text: $text}]' <<<"$reasons"); }
note() { notes=$(jq -c --arg t "$1" '. + [$t]' <<<"$notes"); }
api() { gh api --hostname "$host" "$@"; }

## The PR as it is now. GitHub works out mergeability in the background after a push: ask again briefly first.
## A closed or merged PR never gets one, so there is nothing to wait for.
for wait in 0 ${PR_GATE_MERGEABLE_WAIT:-3 5 10}; do
  sleep "$wait"
  pr=$(api "repos/$slug/pulls/$number" 2>/dev/null) || pr=""
  [[ -n $pr && $(jq -r '"\(.state) \(.mergeable)"' <<<"$pr") == "open null" ]] || break
done
[[ -n $pr ]] && jq -e 'type == "object"' <<<"$pr" >/dev/null 2>&1 || { add owner github "GitHub did not return the PR"; pr='{}'; }
base_ref=$(jq -r '.base.ref // empty' <<<"$pr")
live=$(jq -r '.head.sha // empty' <<<"$pr")
[[ $(jq -r '.state // empty' <<<"$pr") == open ]] || add owner state "the PR is not open ($(jq -r '.state // "unknown"' <<<"$pr"))"
[[ $live == "$head" ]] || add owner stale "the head moved from ${head:0:7} to ${live:0:7} since the review pinned it"
[[ $(jq -r '.draft' <<<"$pr") == false ]] || add owner state "the PR is a draft"
case $(jq -r 'if .state == "closed" then "closed" else .mergeable end' <<<"$pr") in
  true | closed) ;;   # closed is already a reason of its own
  false) add author conflict "the PR does not merge cleanly into ${base_ref:-its base}" ;;
  *) add owner pending "GitHub has not worked out yet whether the PR merges cleanly" ;;
esac
lines=$(jq -r '(.additions // 0) + (.deletions // 0)' <<<"$pr")

## Policy, from the PR's live base branch only.
mode=observe max_lines=$DEFAULT_MAX_LINES method=squash protected=("${DEFAULT_PROTECTED[@]}")
if [[ -z $base_ref ]]; then
  add owner policy "the PR's base branch is unknown, so its policy can't be read"
elif policy=$(api "repos/$slug/contents/.claude/auto-merge.json?ref=$base_ref" -q '.content | @base64d' 2>/dev/null); then
  if jq -e 'type == "object"' <<<"$policy" >/dev/null 2>&1; then
    mode=$(jq -r '.mode // "observe"' <<<"$policy")
    max_lines=$(jq -r '.max_changed_lines // empty' <<<"$policy"); max_lines=${max_lines:-$DEFAULT_MAX_LINES}
    method=$(jq -r '.method // "squash"' <<<"$policy")
    if jq -e '(.protected_paths // []) | type == "array" and all(type == "string")' <<<"$policy" >/dev/null; then
      while IFS= read -r p; do [[ -n $p ]] && protected+=("$p"); done < <(jq -r '.protected_paths[]?' <<<"$policy")
    else add owner policy ".claude/auto-merge.json protected_paths is not a list of strings"; fi
    case $mode in observe|merge) ;; *) add owner policy ".claude/auto-merge.json mode '$mode' is neither observe nor merge"; mode=observe ;; esac
    case $method in merge|squash|rebase) ;; *) add owner policy ".claude/auto-merge.json method '$method' is not merge, squash or rebase"; method=squash ;; esac
    [[ $max_lines =~ ^[0-9]+$ ]] || { add owner policy ".claude/auto-merge.json max_changed_lines is not a number"; max_lines=0; }
  else
    add owner policy ".claude/auto-merge.json on $base_ref is not a JSON object"
  fi
else
  note "no .claude/auto-merge.json on ${base_ref}: observe mode, the gate never merges"
fi
(( lines <= max_lines )) || add owner size "$lines changed lines, above this repo's limit of $max_lines for an unattended merge"

auth=false
if files=$(api --paginate "repos/$slug/pulls/$number/files" -q '.[] | .filename, (.previous_filename // empty)' 2>/dev/null); then
  hits=()
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    # GitHub includes both names on renames. Match path tokens, including authMiddleware.
    if [[ $f =~ (^|[./_-])(auth|Auth|AUTH|oauth|OAuth|OAUTH|rbac|RBAC|acl|ACL|permissions?|Permissions?)(entication|orization|n|z|2)?([./_-]|[A-Z]|$) ]]; then
      auth=true
    fi
    for p in "${protected[@]}"; do
      # shellcheck disable=SC2053  # the right side is a glob on purpose; * also matches /
      if [[ $f == $p ]]; then hits+=("$f"); break; fi
    done
  done <<<"$files"
  (( ${#hits[@]} == 0 )) || add owner protected "touches protected paths, which always need a person: $(printf '%s, ' "${hits[@]:0:5}" | sed 's/, $//')$( (( ${#hits[@]} > 5 )) && echo " and $(( ${#hits[@]} - 5 )) more")"
else
  add owner github "GitHub did not list the changed files"
fi

## Checks on the head. Every required check must have reported and passed. Any other failure is excused only if the
## same check fails on the base too and is not required.
results() { # $1 sha → name<TAB>ok|fail|pending, one line per check, the verdict's own status left out
  { api --paginate "repos/$slug/commits/$1/check-runs" -q '.check_runs[] | [.name,
      (if .status != "completed" then "pending"
       elif (.conclusion | IN("success", "neutral", "skipped")) then "ok" else "fail" end)] | @tsv' &&
    api "repos/$slug/commits/$1/status" -q '.statuses[] | select(.context != "pr-classify") | [.context,
      (if .state == "success" then "ok" elif .state == "pending" then "pending" else "fail" end)] | @tsv'; } 2>/dev/null
}
if [[ $phase != --pre ]]; then
  # Required by branch protection or by a ruleset. Unreadable → no failure can be excused.
  required_ok=1
  required=$(api "repos/$slug/branches/$base_ref" -q '.protection.required_status_checks.contexts[]?' 2>/dev/null) || required_ok=0
  rules=$(api "repos/$slug/rules/branches/$base_ref" -q '.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context' 2>/dev/null) \
    && required+=$'\n'"$rules"
  if head_checks=$(results "$head"); then
    base_sha=$(jq -r '.base.sha // empty' <<<"$pr")
    base_checks=$( [[ -n $base_sha ]] && results "$base_sha" || true)
    [[ -n $head_checks ]] || note "no CI checks on this head: the reviewer's own runs are the only test evidence"
    while IFS= read -r name; do
      [[ -n $name ]] || continue
      grep -qxF -- "$name" < <(cut -f1 <<<"$head_checks") \
        || add owner pending "required check '$name' has not reported on this head"
    done <<<"$required"
    while IFS=$'\t' read -r name res; do
      [[ -n $name ]] || continue
      case $res in
        ok) ;;
        pending) add owner pending "check '$name' has not finished" ;;
        fail)
          if (( required_ok )) && grep -qxF "$name"$'\tfail' <<<"$base_checks" && ! grep -qxF "$name" <<<"$required"; then
            note "check '$name' fails on the base too and is not required: not this PR's"
          else
            add author checks "check '$name' fails on this head"
          fi ;;
      esac
    done <<<"$head_checks"
  else
    add owner github "GitHub did not list the checks on ${head:0:7}"
  fi
fi

## Every reviewer that should have finished and didn't, one line each. Fails when that can't be worked out.
ROWS='def rows: type == "array" and all(type == "object" and (.name | type == "string")
  and (.status | IN("finished", "failed", "skipped", "unknown")));'
unreviewed() {
  if [[ ! -e $dir/reviewers.json ]]; then
    # Not a run.sh run dir: /pr-classify's by-hand fallback, where one classifier reviews and a person is present.
    jq -r '.reviewers | (if any(.name == "classifier") then empty else "no classifier reviewed it" end),
      (.[] | select(.status != "finished") | "reviewer \(.name) did not finish (\(.status))")' "$dir/verdict.json"
    return
  fi
  # Disk says who ran. Only the session can say why it left an expert out, so both lists count and must agree.
  jq -nr --argjson auth "$auth" --slurpfile experts "$EXPERTS" --slurpfile disk "$dir/reviewers.json" --slurpfile v "$dir/verdict.json" "$ROWS"'
    def row($name): map(select(.name == $name))
      | if length == 1 then .[0] else {status: (if length == 0 then "missing" else "listed twice" end)} end;
    if ($experts | length) == 1 and ($disk | length) == 1 and ($disk[0] | rows)
      and ($experts[0] | (.always | type == "array" and length > 0 and all(type == "string"))
        and (.experts | type == "array" and all(type == "object" and (.name | type == "string")))) then $experts[0]
    else error("malformed") end
    | (.always[] | {name: ., expert: false}), (.experts[] | {name, expert: true})
    | .name as $name | ($disk[0] | row($name)) as $ran | ($v[0].reviewers | row($name)) as $said
    | if $ran.status != $said.status then "reviewer \($name) is \($said.status) in the verdict and \($ran.status) on disk"
      elif $ran.status == "finished" then empty
      elif .expert and ($auth and $name == "intruder" | not) and $ran.status == "skipped" then
        if $said.why | type == "string" and test("\\S") then empty else "reviewer \($name) was skipped without a reason" end
      else "reviewer \($name) did not finish (\($ran.status))" end'
}

## The reviewer's ledger. Its class is the ceiling; its rows must support it, and every field the gate relies on is checked.
if [[ $phase != --pre ]]; then
  v=$dir/verdict.json
  if ! jq -e 'type == "object"' "$v" >/dev/null 2>&1; then
    add owner verdict "no readable pr-review verdict for ${head:0:7}"
  elif ! jq -e --arg h "$head" '.head == $h and .stale == false' "$v" >/dev/null 2>&1; then
    add owner verdict "the pr-review verdict is for another head or stale"
  elif ! shape=$(jq -r "$ROWS"'
      def level: type == "string" and test("^E[1-4]$");
      [ (if (.reasons // []) | type == "array" and all(type == "object" and (.text | type == "string")) then empty else "reasons" end),
        (if (.issues // []) | type == "array" and all(type == "object") then empty else "issues" end),
        (if .class | IN("auto-merge", "review-required") then empty else "class" end),
        (if .class != "auto-merge" then empty else
          (if .spec | type == "object" then empty else "spec" end),
          (if .ledger | type == "array" and length > 0 and all(type == "object"
              and (.kind | IN("spec", "rule", "risk", "check")) and (.claim | type == "string")
              and (.required | level) and ((.proof | level) or .proof == "unproven")
              and (.result | IN("proven", "author", "decision", "gap", "disproven"))) then empty else "ledger" end),
          (if .reviewers | rows then empty else "reviewers" end)
        end) ] | join(", ")' "$v" 2>/dev/null); then
    add owner verdict "the pr-review verdict could not be read as a ledger"
  elif [[ -n $shape ]]; then
    add owner verdict "the pr-review verdict is malformed: $shape"
  else
    reasons=$(jq -c --slurpfile v "$v" '. + [$v[0].reasons[]? | {by: (if .by == "author" then "author" else "owner" end), kind: (.kind // "review" | tostring), text}]' <<<"$reasons")
    vclass=$(jq -r .class "$v")
    if [[ $vclass == review-required ]]; then
      jq -e '(.reasons // []) | length > 0' "$v" >/dev/null || add owner verdict "the reviewer said review required without naming why"
    elif contra=$(jq -r '
        def rank: {"E1": 1, "E2": 2, "E3": 3, "E4": 4}[.] // 0;
        (if .spec.written_before_pr != true then "no spec was written before the PR" else empty end),
        (if ([.ledger[] | select(.kind == "spec")] | length) == 0 then "no spec requirement is in the ledger" else empty end),
        (.ledger[] | select(.result != "proven") | "\"\(.claim)\" is \(.result)"),
        (.ledger[] | select(.result == "proven" and ((.proof | rank) < (.required | rank))) | "\"\(.claim)\" needs \(.required) and has \(.proof)"),
        (if ((.issues // []) | length) > 0 then "it raises \(.issues | length) issue(s)" else empty end)' "$v" 2>/dev/null); then
      contra+=$'\n'$(unreviewed 2>/dev/null) || contra+=$'\n'"who reviewed can't be read from reviewers.json and experts.json"
      while IFS= read -r c; do [[ -n $c ]] && add owner verdict "the review says auto-merge, but $c"; done <<<"$contra"
    else
      add owner verdict "the pr-review ledger could not be checked"
    fi
  fi
fi

if [[ $(jq length <<<"$reasons") == 0 ]]; then class=auto-merge; else class=review-required; fi
merged=false

if [[ $phase == --final ]]; then
  if [[ $class == auto-merge && $mode == merge ]]; then
    if out=$(api -X PUT "repos/$slug/pulls/$number/merge" -f sha="$head" -f merge_method="$method" 2>&1); then
      merged=true
    else
      class=review-required; add owner merge "GitHub refused the merge: $(tr '\n' ' ' <<<"$out" | cut -c1-200)"
    fi
  fi
  # The verdict as a commit status on the judged SHA. pending, not failure: GitHub's combined state must not read it as red CI.
  if [[ $class == auto-merge ]]; then st=success desc="auto-merge"; else st=pending desc="review required"; fi
  api "repos/$slug/statuses/$head" -f context=pr-classify -f state="$st" -f description="$desc" >/dev/null 2>&1 \
    || note "could not record the pr-classify status"
  # Speak only when the PR's own review comment no longer tells the whole story: a merge, or an auto-merge overruled.
  body=""
  if [[ $merged == true ]]; then
    body="🚀 **Merged \`${head:0:7}\`** by the pr-classify gate: every ledger row proven, checks green, the repo's policy allows unattended merges."
  elif [[ ${vclass:-} == auto-merge ]]; then
    body="👀 **Review required** at \`${head:0:7}\`, though the review proposed auto-merge:"$'\n'"$(jq -r '.[] | "- **\(.by)** · \(.text)"' <<<"$reasons")"
  fi
  if [[ -n $body ]]; then
    api "repos/$slug/issues/$number/comments" -f body="<!-- pr-gate:$head -->"$'\n'"$body"$'\n\n'"<sub>AI merge gate · deterministic checks on pr-review's ledger</sub>" >/dev/null 2>&1 \
      || note "could not comment on the PR"
  fi
fi

out=$dir/gate.json; [[ $phase == --pre ]] && out=$dir/eligibility.json
jq -n --arg head "$head" --arg class "$class" --arg mode "$mode" --argjson merged "$merged" \
  --argjson reasons "$reasons" --argjson notes "$notes" --argjson lines "${lines:-0}" --argjson max "$max_lines" \
  '{head: $head, class: $class, mode: $mode, merged: $merged, changed_lines: $lines, max_changed_lines: $max,
    reasons: $reasons, notes: $notes}' > "$out.tmp" && mv "$out.tmp" "$out" || exit 1
jq -r '"gate: \(.class)\(if .merged then ", merged" else "" end) (\(.mode)); \(.reasons | length) reason(s)"' "$out"
