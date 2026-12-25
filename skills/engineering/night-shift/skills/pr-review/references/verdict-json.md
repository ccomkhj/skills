# verdict.json

Written to `<run dir>/verdict.json` before publishing. It is the ledger [gate.sh](../../pr-classify/scripts/gate.sh) decides from, and what a driver briefs a fix session with. The PR comment is prose for people. This file is what code reads.

```json
{
  "head": "<full head SHA that was judged, from pin.json>",
  "stale": false,
  "class": "auto-merge | review-required",
  "spec": {"source": "<issue URL, spec file, or 'PR body only'>", "written_before_pr": true},
  "ledger": [
    {"kind": "spec | rule | risk | check", "claim": "...", "required": "E1-E4", "proof": "E1-E4 | unproven",
     "result": "proven | author | decision | gap | disproven", "evidence": "<command and result, or what is missing>"}
  ],
  "reviewers": [{"name": "classifier", "status": "finished | failed | skipped | unknown", "why": "<absent when finished; for a skipped expert, your reason>"}],
  "issues": [{"risk": "high | medium | low", "where": "path:line", "title": "...", "evidence": "...", "found_by": ["classifier", "main agent"]}],
  "reasons": [{"by": "author | owner", "kind": "issue | evidence | spec | decision | checks | scope", "text": "..."}],
  "follow_ups": ["<what is left after the merge or about the past, and who does it>"],
  "failed_checks": ["<name of each check that fails because of this PR>"]
}
```

- `class` is the reviewer's proposal per [verdict.md](../../pr-classify/references/verdict.md). gate.sh rejects an auto-merge the rows don't support.
- `written_before_pr` is true only for an issue or spec file whose requirements predate the PR. A PR body alone is false.
- `follow_ups` never stop a merge; gate.sh ignores them.
- Every ledger row that isn't `proven`, and every issue, has a matching reason, so a reader of `reasons` alone knows what stops the merge.
- `by: author` means a commit can clear it, so an unattended driver sends it back to the builder. Use it for issues, failing checks, and missing evidence the author can produce: a test, a reproduction. Use `by: owner` for anything only a person can settle.
- PR state, mode, size and protected paths are never in `reasons`: gate.sh adds them itself, so a copy shows twice.
- `reviewers` is the output of [reviewers.sh](../scripts/reviewers.sh), one row per name in [experts.json](experts.json). It comes from disk because the session's memory has credited reviewers that never started. Edit only `why`, and only on a skipped reviewer. A skipped expert comes without one: write what in this diff leaves it nothing to do. If the script fails, write every name as `unknown`, with its error as `why`.
- `found_by` names everyone who found the issue:
  - A name from experts.json, such as `classifier` or `breaker`: that reviewer subagent.
  - `main agent`: this session's own reading.
  - `CI`: a failing check.
- A reviewer subagent may be in `found_by` only when its status is `finished`. If you did its reading yourself, the credit is `main agent`.
- gate.sh rejects an auto-merge unless every reviewer finished, or is an expert skipped with a `why`. It compares `reviewers` with `<run dir>/reviewers.json`, which run.sh takes from disk after the session ends. It doesn't read `found_by`.
- Written by hand (`/pr-classify` where pr-review can't run), there are no records to list. Write only who reviewed: `reviewers` is `[{"name": "classifier", "status": "finished"}]` once its report is in, and `found_by` is `["classifier"]`, or `["main agent"]` for what your own session found.
- `issues` holds exactly the issues the PR comment raises, nothing dropped in verification.
- `stale` is true when the PR head moved since the pin; gate.sh then ignores the rest.
