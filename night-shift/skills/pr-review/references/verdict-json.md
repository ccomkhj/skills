# verdict.json

Written to `<run dir>/verdict.json` before publishing. It is the ledger [gate.sh](../../pr-classify/scripts/gate.sh) decides from, and what a driver briefs a fix session with. The PR comment is prose for people. This file is what code reads.

```json
{
  "head": "<full head SHA that was judged, from pin.json>",
  "stale": false,
  "class": "auto-merge | review-required",
  "spec": {"source": "<issue URL, spec file, or 'PR body only'>", "owner_authored": true},
  "ledger": [
    {"kind": "spec | rule | risk | check", "claim": "...", "required": "E1-E4", "proof": "E1-E4 | unproven",
     "result": "proven | author | decision | gap | disproven", "evidence": "<command and result, or what is missing>"}
  ],
  "issues": [{"risk": "high | medium | low", "where": "path:line", "title": "...", "evidence": "..."}],
  "reasons": [{"by": "author | owner", "kind": "issue | evidence | spec | decision | checks | scope", "text": "..."}],
  "failed_checks": ["<name of each check that fails because of this PR>"]
}
```

- `class` is the reviewer's proposal per [verdict.md](../../pr-classify/references/verdict.md). gate.sh rejects an auto-merge the rows don't support.
- `owner_authored` is true only for a spec the owner wrote: a linked issue or spec file. A PR body alone is false.
- Every ledger row that isn't `proven`, and every issue, has a matching reason, so a reader of `reasons` alone knows what stops the merge.
- `by: author` means a commit can clear it, so an unattended driver sends it back to the builder. Use it for issues, failing checks, and missing evidence the author can produce: a test, a reproduction. Use `by: owner` for anything only a person can settle.
- `issues` holds exactly the issues the PR comment raises, nothing dropped in verification.
- `stale` is true when the PR head moved since the pin; gate.sh then ignores the rest.
