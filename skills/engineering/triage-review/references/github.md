# GitHub: fetch and reply

## Fetch

One call returns threads (with resolved/outdated state), review bodies and PR comments:

```bash
gh api graphql -F owner=OWNER -F repo=REPO -F pr=NUMBER -f query='
query($owner:String!,$repo:String!,$pr:Int!){repository(owner:$owner,name:$repo){pullRequest(number:$pr){
  headRefName baseRefName
  reviewThreads(first:100){nodes{id isResolved isOutdated path line
    comments(first:20){nodes{author{login} body url}}}}
  reviews(first:50){nodes{author{login} state body url}}
  comments(first:100){nodes{author{login} body url}}
}}}'
```

- Triage threads with `isResolved: false`. An `isOutdated` thread may already be fixed by a later commit: check the current code.
- Review bodies (Codex summary, pr-review verdict) can hold findings that have no thread.
- Skip noise: deploy and link bots (`vercel`, `linear`), and comments that only trigger a reviewer (`@codex`).

## Reply

Replies go out under the user's name, so each one opens with the 🐦 line below: the reviewer must see that an agent answered.

Thread (by its `id`, `PRRT_…`):

```bash
gh api graphql -f id=PRRT_xxx -f body='> 🐦 Written by **HJ-Bot (AI author)**

Fixed in abc1234: …' -f query='
mutation($id:ID!,$body:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:$id,body:$body}){comment{url}}}'
```

A finding without a thread (review body or PR comment) gets one PR comment that covers all of them, linking each source `url`:

```bash
gh pr comment NUMBER --body '> 🐦 Written by **HJ-Bot (AI author)**

…'
```
