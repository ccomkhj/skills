#!/usr/bin/env bash
# Drives pr-classify's gate.sh against a stub gh that serves fixture JSON, and checks the class, the reasons,
# whether it merged, and what it asked GitHub to do.
#
#   tests/night-shift/gate_test.sh
set -uo pipefail

SKILLS=$(cd "$(dirname "$0")/../../skills/engineering" && pwd)
GATE=$SKILLS/pr-classify/scripts/gate.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/api"
export T PATH=$T/bin:$PATH
H=1111111111111111111111111111111111111111 B=2222222222222222222222222222222222222222

# Stub gh api: GET serves $T/api/<path with / → _>.json (404 when missing) through -q; PUT/POST are logged.
cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ $1 == api ]] || exit 1; shift
method=GET q="" path=""
while (( $# )); do
  case $1 in
    --hostname) shift 2 ;; --paginate) shift ;;
    -X) method=$2; shift 2 ;; -q) q=$2; shift 2 ;; -f) echo "$method ${path} $2" >> "$T/writes"; shift 2 ;;
    *) path=$1; shift ;;
  esac
done
if [[ $method != GET ]]; then
  echo "$method $path" >> "$T/writes"
  [[ $path == */merge && -f $T/refuse_merge ]] && { echo "Required status check is expected" >&2; exit 1; }
  echo '{}'; exit 0
fi
f=$T/api/$(tr '/?=' '___' <<<"$path").json
[[ -f $f ]] || { echo "HTTP 404" >&2; exit 1; }
if [[ -n $q ]]; then jq -r "$q" "$f"; else cat "$f"; fi
EOF
chmod +x "$T/bin/gh"

put() { printf '%s\n' "$2" > "$T/api/$(tr '/?=' '___' <<<"$1").json"; }
# A PR that should auto-merge: open, clean, small, ordinary files, green checks, a fully proven ledger, every reviewer finished, policy merge.
fixture() {
  rm -rf "${T:?}/api" "${T:?}/run" "${T:?}/writes" "${T:?}/refuse_merge"; mkdir -p "$T/api" "$T/run"
  put repos/o/r/pulls/7 "$(jq -n --arg h $H --arg b $B '{state: "open", draft: false, mergeable: true, additions: 40, deletions: 10, head: {sha: $h}, base: {sha: $b, ref: "main"}}')"
  put repos/o/r/pulls/7/files '[{"filename": "src/app.py"}, {"filename": "tests/test_app.py"}]'
  put repos/o/r/commits/$H/check-runs '{"check_runs": [{"name": "test", "status": "completed", "conclusion": "success"}]}'
  put repos/o/r/commits/$H/status '{"statuses": []}'
  put repos/o/r/commits/$B/check-runs '{"check_runs": []}'
  put repos/o/r/commits/$B/status '{"statuses": []}'
  put repos/o/r/branches/main '{"protection": {"required_status_checks": {"contexts": ["test"]}}}'
  policy '{"mode": "merge"}'
  jq '[.experts[].name | {name: ., status: "finished"}]' "$SKILLS/pr-review/references/experts.json" > "$T/run/reviewers.json"
  jq -n --arg h $H --slurpfile r "$T/run/reviewers.json" '{head: $h, stale: false, class: "auto-merge", spec: {source: "issue #3", written_before_pr: true},
    ledger: [{kind: "spec", claim: "export writes one file per document", required: "E3", proof: "E3", result: "proven", evidence: "ran it"},
             {kind: "risk", claim: "old exports still open", required: "E3", proof: "E4", result: "proven", evidence: "ran app"}],
    reviewers: $r[0], issues: [], reasons: []}' > "$T/run/verdict.json"
}
policy() { put "repos/o/r/contents/.claude/auto-merge.json?ref=${2:-main}" "$(jq -n --arg c "$(printf '%s' "$1" | base64 | tr -d '\n')" '{content: $c}')"; }
verdict() { jq "$1" "$T/run/verdict.json" > "$T/v" && mv "$T/v" "$T/run/verdict.json"; }
# Change one reviewer's row in both lists: $1 name, $2 a jq filter on the row. said and ran change one list only.
said() { verdict ".reviewers |= map(if .name == \"$1\" then $2 else . end)"; }
ran() { jq "map(if .name == \"$1\" then $2 else . end)" "$T/run/reviewers.json" > "$T/v" && mv "$T/v" "$T/run/reviewers.json"; }
both() { said "$@"; ran "$@"; }
gate() { "$GATE" https://github.com/o/r/pull/7 $H "$T/run" "$@" > "$T/out" 2>&1; }
cls() { jq -r .class "$T/run/${1:-gate}.json"; }
has() { jq -e --arg by "$1" --arg s "$2" '[.reasons[] | select(.by == $by and (.text | contains($s)))] | length > 0' "$T/run/${3:-gate}.json" >/dev/null; }
merged() { grep -q "PUT repos/o/r/pulls/7/merge" "$T/writes" 2>/dev/null; }

fails=0
expect() { local name=$1; shift; if "$@"; then echo "PASS  $name"; else echo "FAIL  $name"; fails=$((fails + 1)); fi; }

echo "== everything proven and green: auto-merge, merged on --final, pinned to the head"
fixture; gate --final
expect "class auto-merge" [ "$(cls)" = auto-merge ]
expect "no reasons" [ "$(jq '.reasons | length' "$T/run/gate.json")" = 0 ]
expect "merged through the API" merged
expect "the merge is pinned to the judged head" grep -q "PUT repos/o/r/pulls/7/merge sha=$H" "$T/writes"
expect "with the default method, squash" grep -q "merge_method=squash" "$T/writes"
expect "gate.json says merged" [ "$(jq -r .merged "$T/run/gate.json")" = true ]
expect "status success 'auto-merge' on the head" grep -q "repos/o/r/statuses/$H description=auto-merge" "$T/writes"
expect "one comment says the gate merged it" grep -q "issues/7/comments body=<!-- pr-gate:$H -->" "$T/writes"

echo "== without --final nothing is written to GitHub"
fixture; gate
expect "class auto-merge" [ "$(cls)" = auto-merge ]
expect "no writes" [ ! -f "$T/writes" ]

echo "== no policy file: observe mode never merges"
fixture; rm "$T/api/repos_o_r_contents_.claude_auto-merge.json_ref_main.json"; gate --final
expect "class still auto-merge" [ "$(cls)" = auto-merge ]
expect "mode observe" [ "$(jq -r .mode "$T/run/gate.json")" = observe ]
expect "not merged" bash -c '! grep -q "pulls/7/merge" "$T/writes"'
expect "the note says why" jq -e '.notes[] | select(contains("observe"))' "$T/run/gate.json"

echo "== the policy is read from the base branch, never from the PR"
fixture; gate
expect "the gate asked for ref=main" [ -f "$T/api/repos_o_r_contents_.claude_auto-merge.json_ref_main.json" ]

echo "== each ledger shortfall blocks, as the owner's call or the author's"
fixture; verdict '.ledger[0].result = "author"'; gate
expect "author-only evidence → review required" [ "$(cls)" = review-required ]
expect "named in the reasons" has owner "is author"
fixture; verdict '.ledger[1].proof = "E2"'; gate
expect "proof below its required level → review required" has owner "needs E3 and has E2"
fixture; verdict '.spec.written_before_pr = false'; gate
expect "no spec from before the PR doesn't stop a merge" [ "$(cls)" = auto-merge ]
expect "but the gate notes it" jq -e '.notes[] | select(contains("no spec from before the PR"))' "$T/run/gate.json"
fixture; verdict '.spec.written_before_pr = false | .ledger[0].result = "gap"'; gate
expect "without a spec, an unproven claim still blocks" has owner "is gap"
fixture; verdict '.spec.written_before_pr = false | .class = "review-required" | .reasons = [{by: "owner", kind: "decision", text: "deletes saved exports"}]'; gate
expect "and so does a decision the reviewer names" has owner "deletes saved exports"
fixture; gate
expect "with a spec there is no such note" jq -e '.notes | any(contains("no spec")) | not' "$T/run/gate.json"
fixture; verdict '.spec = {source: "issue #3", owner_authored: true}'; gate
expect "a ledger that doesn't say whether a spec came first is malformed" has owner "malformed: spec"
fixture; verdict '.follow_ups = ["run the backfill after the deploy"]'; gate
expect "a follow-up doesn't stop a merge" [ "$(cls)" = auto-merge ]
fixture; verdict '.ledger = [.ledger[] | select(.kind != "spec")]'; gate
expect "no spec row → review required" has owner "no spec requirement"
fixture; verdict '.issues = [{risk: "low", where: "a:1", title: "typo in message", evidence: "x"}]'; gate
expect "even a low issue → review required" has owner "raises 1 issue"
fixture; verdict '.class = "review-required" | .reasons = [{by: "author", kind: "evidence", text: "no test for the 404 path"}]'; gate
expect "the reviewer's own reason is carried, with who can clear it" has author "no test for the 404 path"
fixture; verdict '.class = "review-required" | .reasons = []'; gate
expect "review required with no reason is itself a reason" has owner "without naming why"
fixture; verdict '.class = "Merge"'; gate
expect "an unknown class is not trusted" has owner "malformed: class"
fixture; verdict ".head = \"$B\""; gate
expect "a verdict for another head → review required" has owner "another head"
fixture; rm "$T/run/verdict.json"; gate
expect "no verdict → review required" has owner "no readable pr-review verdict"

echo "== a malformed ledger never merges"
mal() { fixture; verdict "$1"; gate --final; [ "$(cls)" = review-required ] && ! merged; }
expect "spec as a string" mal '.spec = "issue #3"'
expect "ledger rows as strings" mal '.ledger = ["export works"]'
expect "a numeric level next to a high issue" mal '.issues = [{risk: "high"}] | .ledger[0].required = 4'
expect "a row with no required level" mal 'del(.ledger[0].required)'
expect "a lowercase level" mal '.ledger[1].required = "e4"'
expect "an unknown result" mal '.ledger[0].result = "ok"'
expect "reasons as strings" mal '.reasons = ["looks fine"]'
expect "issues not a list" mal '.issues = "none"'
expect "and gate.json is still written" [ -f "$T/run/gate.json" ]

expect "no reviewers" eval 'mal "del(.reviewers)" && has owner "malformed: reviewers"'
expect "reviewers as strings" eval 'mal ".reviewers = [\"classifier\"]" && has owner "malformed: reviewers"'
expect "a reviewer without a name" eval 'mal ".reviewers += [{status: \"finished\"}]" && has owner "malformed: reviewers"'
expect "a reviewer with an unknown status word" eval 'mal ".reviewers += [{name: \"x\", status: \"done\"}]" && has owner "malformed: reviewers"'

echo "== every row proven, but a reviewer didn't finish: never merges, and the reason names it"
blocks() { gate --final; [ "$(cls)" = review-required ] && ! merged && has owner "$1"; }
for name in standards spec breaker operator intruder scaler migrator; do
  for status in failed unknown; do
    fixture; both $name ".status = \"$status\" | .why = \"it says why\""
    expect "$name $status" blocks "reviewer $name did not finish ($status)"
  done
  fixture; both $name empty
  expect "$name in neither list" blocks "reviewer $name did not finish (missing)"
done

echo "== any reviewer may be left out, with a reason"
for name in standards spec breaker operator scaler migrator; do
  fixture; both $name '.status = "skipped"'
  expect "$name skipped without a reason" blocks "reviewer $name was skipped without a reason"
done
fixture; verdict '.reviewers[] |= (.status = "skipped" | .why = "one word in a README")'; cp "$T/run/verdict.json" "$T/v"
jq '.reviewers' "$T/v" > "$T/run/reviewers.json"; gate --final
expect "all skipped with reasons → merged" eval '[ "$(cls)" = auto-merge ] && merged'
skip_intruder() { fixture; both intruder '.status = "skipped"'; said intruder '.why = "no access changes"'; }
skip_intruder
gate --final
expect "ordinary paths allow a justified skip" merged
for path in src/auth/login.ts src/permissions.py src/authMiddleware.ts src/oauth2/token.go; do
  skip_intruder
  put repos/o/r/pulls/7/files "[{\"filename\":\"src/new.ts\",\"previous_filename\":\"$path\"}]"
  expect "cannot skip intruder on $path" blocks "reviewer intruder did not finish (skipped)"
done

fixture; both breaker '.status = "skipped"'; said breaker '.why = "only a README changed"'; gate --final
expect "skipped with a reason → merged" eval '[ "$(cls)" = auto-merge ] && merged'
for why in 'del(.why)' '.why = ""' '.why = " \n"' '.why = null' '.why = 1'; do
  fixture; both breaker '.status = "skipped"'; said breaker "$why"
  expect "skipped with $why" blocks "reviewer breaker was skipped without a reason"
done

echo "== the session's report and the records on disk must agree"
fixture; ran breaker '.status = "skipped"'
expect "it claims finished, disk says skipped" blocks "reviewer breaker is finished in the verdict and skipped on disk"
fixture; ran spec '.status = "failed"'
expect "it claims finished, disk says failed" blocks "reviewer spec is finished in the verdict and failed on disk"
fixture; said breaker '.status = "skipped" | .why = "only a README changed"'
expect "it claims skipped, disk says finished" blocks "reviewer breaker is skipped in the verdict and finished on disk"
fixture; ran standards empty
expect "it claims finished, disk doesn't list it" blocks "reviewer standards is finished in the verdict and missing on disk"
fixture; verdict '.reviewers += [{name: "breaker", status: "failed"}]'
expect "it lists one twice" blocks "reviewer breaker is listed twice in the verdict"

echo "== a reviewers.json that names nobody is not a pass"
for bad in '' 'null' '[' '{}' '["classifier"]' '[{"name": "classifier"}]'; do
  fixture; printf '%s' "$bad" > "$T/run/reviewers.json"
  expect "reviewers.json: '$bad'" blocks "who reviewed can't be read"
done
fixture; echo '[]' > "$T/run/reviewers.json"
expect "reviewers.json: '[]'" blocks "reviewer standards is finished in the verdict and missing on disk"

echo "== the reviewers come from pr-review's experts.json beside the gate, found through the install link"
cp -R "$SKILLS" "$T/skills"; mkdir "$T/installed"; ln -s "$T/skills/pr-classify" "$T/installed/pr-classify"
real=$GATE GATE=$T/installed/pr-classify/scripts/gate.sh experts=$T/skills/pr-review/references/experts.json
fixture; gate --final
expect "all finished → merged" merged
jq '.experts += [{name: "extra"}]' "$experts" > "$T/v"; mv "$T/v" "$experts"; fixture
expect "an expert added to the file is required at once" blocks "reviewer extra did not finish (missing)"
for bad in '' 'null' '[]' '{' '{"experts": []}' '{"experts": ["breaker"]}' '{"experts": [{}]}'; do
  fixture; printf '%s' "$bad" > "$experts"
  expect "experts.json: '$bad'" blocks "who reviewed can't be read"
done
fixture; rm "$experts"
expect "no experts.json" blocks "who reviewed can't be read"
GATE=$real

echo "== by hand, without run.sh's reviewers.json: the classifier is enough"
byhand() { fixture; rm "$T/run/reviewers.json"; verdict ".reviewers = $1"; }
byhand '[{name: "classifier", status: "finished"}]'; gate --final
expect "classifier finished → merged" eval '[ "$(cls)" = auto-merge ] && merged'
byhand '[]'
expect "no reviewer" blocks "no classifier reviewed it"
byhand '[{name: "standards", status: "finished"}]'
expect "no classifier" blocks "no classifier reviewed it"
byhand '[{name: "classifier", status: "failed"}]'
expect "a failed classifier" blocks "reviewer classifier did not finish (failed)"
byhand '[{name: "classifier", status: "finished"}, {name: "spec", status: "skipped", why: "x"}]'
expect "another row that didn't finish" blocks "reviewer spec did not finish (skipped)"

echo "== a review-required verdict keeps its own reasons only"
fixture; both breaker '.status = "failed"'; verdict '.class = "review-required" | .reasons = [{by: "owner", kind: "decision", text: "x"}]'; gate
expect "a failed reviewer adds none" [ "$(jq -c '[.reasons[].text]' "$T/run/gate.json")" = '["x"]' ]
fixture; verdict '.class = "review-required" | .reasons = [{by: "owner", kind: "decision", text: "x"}] | del(.reviewers)'; gate
expect "nor do missing reviewers" [ "$(jq -c '[.reasons[].text]' "$T/run/gate.json")" = '["x"]' ]

echo "== the PR's identity and base come from the caller and GitHub, never from the run dir"
fixture; policy '{"mode": "merge", "max_changed_lines": 99999}' feature; rm "$T/api/repos_o_r_contents_.claude_auto-merge.json_ref_main.json"
echo '{"repo": "github.com/o/r", "number": 8, "base_ref": "feature"}' > "$T/run/pin.json"; gate --final
expect "a pin.json pointing at another branch's policy is ignored" [ "$(jq -r .mode "$T/run/gate.json")" = observe ]
expect "and nothing merges" bash -c '! grep -q "/merge" "$T/writes"'
expect "bad arguments are refused" bash -c '! "$0" https://github.com/o/r/pull/7 short "$1"' "$GATE" "$T/run"

echo "== deterministic facts the reviewer cannot override"
fixture; put repos/o/r/pulls/7/files '[{"filename": "src/app.py"}, {"filename": ".github/workflows/ci.yml"}]'; gate --final
expect "a protected path → review required" has owner ".github/workflows/ci.yml"
expect "and nothing merged" bash -c '! grep -q "pulls/7/merge" "$T/writes"'
expect "status pending 'review required'" grep -q "description=review required" "$T/writes"
expect "the gate says why it overruled the review's auto-merge" grep -q "though the review proposed auto-merge" "$T/writes"
fixture; verdict '.class = "review-required" | .reasons = [{by: "owner", kind: "decision", text: "x"}]'; gate --final
expect "no gate comment when it agrees with a review required" bash -c '! grep -q "issues/7/comments" "$T/writes"'
fixture; put repos/o/r/pulls/7/files '[{"filename": "db/migrations/0003_drop.sql"}]'; gate
expect "a migration → review required" has owner "db/migrations/0003_drop.sql"
fixture; put repos/o/r/pulls/7/files '[{"filename": "src/new.py", "previous_filename": "AGENTS.md"}]'; gate
expect "renaming a protected file away → review required" has owner "AGENTS.md"
fixture; policy '{"mode": "merge", "protected_paths": ["src/billing/*"]}'; put repos/o/r/pulls/7/files '[{"filename": "src/billing/refund.py"}]'; gate
expect "the repo can add protected paths" has owner "src/billing/refund.py"
fixture; policy '{"mode": "merge", "max_changed_lines": 30}'; gate
expect "over the size limit → review required" has owner "50 changed lines, above this repo's limit of 30"
fixture; put repos/o/r/pulls/7 "$(jq '.head.sha = "3333333"' "$T/api/repos_o_r_pulls_7.json")"; gate
expect "the head moved → review required" has owner "head moved"
fixture; put repos/o/r/pulls/7 "$(jq '.draft = true' "$T/api/repos_o_r_pulls_7.json")"; gate
expect "a draft → review required" has owner "draft"
fixture; put repos/o/r/pulls/7 "$(jq '.mergeable = false' "$T/api/repos_o_r_pulls_7.json")"; gate
expect "a conflict is the author's to fix" has author "does not merge cleanly"
fixture; put repos/o/r/pulls/7 "$(jq '.state = "closed" | .mergeable = null' "$T/api/repos_o_r_pulls_7.json")"
SECONDS=0; PR_GATE_MERGEABLE_WAIT="5" gate
expect "a merged PR → review required" has owner "not open"
expect "and is not reported as waiting for mergeability" [ "$(jq '[.reasons[] | select(.kind == "pending")] | length' "$T/run/gate.json")" = 0 ]
expect "nor waited for" [ "$SECONDS" -lt 5 ]
fixture; put repos/o/r/pulls/7 "$(jq '.mergeable = null' "$T/api/repos_o_r_pulls_7.json")"
PR_GATE_MERGEABLE_WAIT="0 0" gate
expect "mergeability still unknown after retries → review required" has owner "has not worked out yet"
fixture; policy '{"mode": "yolo"}'; gate
expect "an unknown mode is a reason, and falls back to observe" has owner "mode 'yolo'"

echo "== checks"
fixture; put repos/o/r/commits/$H/check-runs '{"check_runs": [{"name": "test", "status": "completed", "conclusion": "failure"}]}'; gate
expect "a failing check is the author's to fix" has author "check 'test' fails"
fixture; put repos/o/r/commits/$H/check-runs '{"check_runs": [{"name": "test", "status": "in_progress", "conclusion": null}]}'; gate
expect "a running check → review required" has owner "has not finished"
fixture; put repos/o/r/commits/$H/check-runs '{"check_runs": [{"name": "test", "status": "completed", "conclusion": "success"}, {"name": "links", "status": "completed", "conclusion": "failure"}]}'
put repos/o/r/commits/$B/check-runs '{"check_runs": [{"name": "links", "status": "completed", "conclusion": "failure"}]}'; gate
expect "a check that fails on the base too and is not required is excused" [ "$(cls)" = auto-merge ]
expect "and noted" jq -e '.notes[] | select(contains("links"))' "$T/run/gate.json"
put repos/o/r/branches/main '{"protection": {"required_status_checks": {"contexts": ["test", "links"]}}}'; gate
expect "unless it is required" has author "check 'links' fails"
rm "$T/api/repos_o_r_branches_main.json"; gate
expect "or the required list cannot be read" has author "check 'links' fails"
fixture; put repos/o/r/commits/$H/check-runs '{"check_runs": []}'; gate --final
expect "a required check that never reported blocks" has owner "required check 'test' has not reported"
expect "and nothing merges" bash -c '! grep -q "pulls/7/merge" "$T/writes"'
fixture; put repos/o/r/branches/main '{"protection": {"enabled": false}}'; put repos/o/r/rules/branches/main '[{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "e2e"}]}}]'; gate
expect "so does one a ruleset requires" has owner "required check 'e2e' has not reported"
fixture; put repos/o/r/commits/$H/status '{"statuses": [{"context": "pr-classify", "state": "pending"}]}'; gate
expect "the verdict's own status is not CI" [ "$(cls)" = auto-merge ]

echo "== GitHub refuses the merge"
fixture; touch "$T/refuse_merge"; gate --final
expect "class drops to review required" [ "$(cls)" = review-required ]
expect "the refusal is the reason" has owner "GitHub refused the merge"
expect "status says review required" grep -q "description=review required" "$T/writes"

echo "== --pre: eligibility before any verdict exists"
fixture; rm "$T/run/verdict.json"; gate --pre
expect "writes eligibility.json, not gate.json" [ -f "$T/run/eligibility.json" -a ! -f "$T/run/gate.json" ]
expect "a missing verdict is not a reason yet" [ "$(cls eligibility)" = auto-merge ]
put repos/o/r/pulls/7/files '[{"filename": "CLAUDE.md"}]'; gate --pre
expect "but a protected path already is" has owner "CLAUDE.md" eligibility
expect "and --pre writes nothing to GitHub" [ ! -f "$T/writes" ]

echo
if (( fails )); then echo "$fails failed"; exit 1; fi
echo "all passed"
