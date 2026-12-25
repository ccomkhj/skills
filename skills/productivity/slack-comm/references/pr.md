# PR post: a PR to review, or one that shipped

Teammates skim the channel. In 20 seconds they should know why the PR exists and
what changes for them. Details stay in the PR and the video.

```
[opener] [repo#N](url) ([TICKET](url))

**Why it's needed:**
[who is stuck and what goes wrong today, 1-2 sentences]

**What's updated:**
- **[change]:** [what is different for the reader]

Demo video ([length]): [Loom](url)
```

- **Opener:** `Review request:` plus an @-mention, or `Released: [outcome]`.
- **State:** check it with `gh pr view --json state,isDraft`. When the user asks for
  a release note before the merge, write it, and tell them to send it after the release.
- **Sources:** the PR, its ticket and its video. Leave out the video line when there is none.
- Aim for 3 bullets. Behaviour before file names. Say what breaks for callers.
- A measured result carries its sample size.

## For customer success

Outside the dev channel, readers care about the customer, not the PR:

```
[What customers can now do, in one sentence]

**What you need to do:** [step, or "nothing"]
[Loom or help article]
```

## Example

```
Released: API keys can now be rotated without downtime [app#123](url) ([ABC-45](url))

**Why it's needed:**
Replacing a key cut off every client still using the old one, so nobody rotated keys.

**What's updated:**
- **Two active keys:** the old key keeps working for 24 hours after a new one is made.
- **Expiry warning:** the settings page shows when the old key stops.

Demo video (2 min): [Loom](url)
```
