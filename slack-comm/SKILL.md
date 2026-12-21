---
name: slack-comm
description: Stage this session's work as a concise Slack draft: a thread reply, an IMPACT/CAUSE/FIX report, or a request to a colleague.
argument-hint: "[slack link] [team name]"
disable-model-invocation: true
---

# slack-comm

Turn this session into a Slack message a busy teammate takes in at a glance. The session is the source; Slack holds what the reader already knows, so write only the **delta**. You stage a draft; the user sends it.

## Step 1 — Read both contexts

- **Agent context:** what this session actually did, found, and decided, and its real deploy state. Invent nothing.
- **Slack context:** given a link, read the thread (`slack_read_thread`) or channel: who asked what, what they proposed, what they're waiting on. No link: DM to Huijo (`slack_search_users`).

**Completion:** you can name the reader, what they already know, and what they're waiting for.

## Step 2 — Pick the shape

- **Reply / request:** someone is waiting or must act. Answer their ask first.
- **Report:** status on an incident or a ship, as IMPACT/CAUSE/FIX/STATUS.

Templates, comms traps, and an example: [references/formats.md](references/formats.md).

**Completion:** one shape chosen and its template read.

## Step 3 — Write the delta, terse

Open with what the reader is waiting for: done, live, or what you need. Then only what differs from their picture (e.g. *Different from your proposal:*), one line per point, at most 4, then `-> *action*` for what they must do. Cut what the thread already says and mechanism detail they won't act on. Keep it true: merged ≠ live, queued ≠ lost; say what was *not* affected; mark a guess "I believe:".

**Completion:** every line is the answer, a delta, or an action; a reply fits one phone screen, a report one minute.

## Step 4 — Stage and report

`slack_send_message_draft`, with `thread_ts` when replying in a thread; this skill only stages, never sends. On `attached_draft_exists`, tell the user to send or delete the existing draft first. Show the staged text with `channel_link`, and flag anything inferred rather than verified.

**Completion:** draft staged; its text and the flags shown in chat.
