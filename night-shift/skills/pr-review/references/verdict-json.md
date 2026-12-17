# verdict.json

Written to `<run dir>/verdict.json` before publishing. Only what a driver consumes: the first three fields choose its next step, the last two brief a fix session.

```json
{
  "head": "<full head SHA that was judged, from pin.json>",
  "action": "Merge | Review | Wait | Fix first",
  "stale": false,
  "issues": [{"risk": "high | medium | low", "where": "path:line", "title": "...", "evidence": "..."}],
  "failed_checks": ["<name of each failed required check>"]
}
```

- `stale` is true when the PR head moved since the pin; the driver then ignores `action`.
- `issues` holds exactly the issues the PR comment raises, nothing dropped in verification.
