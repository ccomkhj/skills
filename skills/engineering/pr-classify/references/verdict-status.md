# Verdict as a commit status

The one place the class → status mapping lives. Written by [gate.sh](../scripts/gate.sh) `--final`, and by `/pr-classify` through it. Read by `/pr-report`, which counts classified PRs and merges that went against the verdict.

| Class (`description`, verbatim) | `state` |
|---|---|
| auto-merge | `success` |
| review required | `pending`: a person still has to look. Not `failure`, so GitHub's combined state never reads the verdict as red CI |

Recorded on the SHA that was judged, never on whatever the head is now. A status notifies no one, and a later push leaves it on the old commit, so it never vouches for code the reviewer didn't see. Older PRs carry the 1.x classes `safe to merge`, `nice to review` and `reject to merge`.
