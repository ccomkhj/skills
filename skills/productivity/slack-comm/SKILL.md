---
name: slack-comm
description: Stage this session's work as a Slack draft, in the format that fits the work (reply, request, status, PR post, or incident report).
argument-hint: "[reply | request | status | pr | report] [slack link, channel or person]"
disable-model-invocation: true
---

# slack-comm

Turn this session into a Slack message a busy teammate takes in at a glance.
Each reader waits for something different: an answer, a decision, a state, a reason
to care. So work out what they wait for first, then write only that.

## 1. Read what they already know

Given a Slack link, read the thread (`slack_read_thread`) and write only what it
doesn't say yet. Without one, the session is all you have.

## 2. Pick one format

| The reader waits for | Read |
|---|---|
| An answer, or whether an alert matters | [references/reply.md](references/reply.md) |
| Nothing yet: you need them to do, check or decide something | [references/request.md](references/request.md) |
| Where the work stands | [references/status.md](references/status.md) |
| A PR to review, or what one shipped | [references/pr.md](references/pr.md) |
| What broke, why, and whether it is fixed | [references/report.md](references/report.md) |

- A format the user names wins.
- An incident fixed by a PR is a **report**; link the PR in it.
- An alert that needs no more than a verdict is a **reply**, not a report.
- Two still fit: take the one whose reader must act. Don't ask, don't mix formats.
- Read only the chosen reference. Its example sets the length and tone.

## 3. Write

- **The first line is what they wait for.** Context comes after.
- **The session is the source.** Never invent work, numbers, PRs or job names.
- **Merged is not live.** Verify the state before you claim it.
- **Mark a guess:** "I expect", "I suspect".
- No team name, date or title when replying in a thread.
- @-mention the person who must act, except in a DM.

## 4. Stage

- **Draft only.** Use `slack_send_message_draft`, never `slack_send_message`. That is
  what makes staging without approval safe. The user reviews and sends in Slack.
- **Where:** the linked thread (`thread_ts`), else the channel or person the user
  named, else the one their instructions (`CLAUDE.md`) set for this format, else a
  DM to the user themself.
- The tool takes standard markdown: `**bold**`, not Slack's `*bold*`.
- `attached_draft_exists`: ask the user to send or delete that draft first.
- Then show the staged text with its `channel_link`, name the format you picked and
  why in one line, and flag anything inferred rather than verified.
