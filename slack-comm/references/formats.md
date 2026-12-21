# slack-comm formats

Slack markup: `*bold*`, `_italic_`, `` `code` ``, triple-backtick blocks; no underline. Keep formatting to the shape below.

## Reply / request

```
<@colleague> [what's done + deploy state + link]. [the ask + when, e.g. "Could you review today? 🙏"]

*Different from your proposal:*   ← or *What changed:* / *What I need:*
• [one line per point, at most 4]
-> *[what they must do, decide, or hold]*
```

- The first line answers what the thread is waiting for; the ticket ID can stay out.
- Bullets carry only what the reader does not already know from the thread.
- Mark every part they must act on with `-> *…*`.

## Report

```
[emoji] *[Team Name]* ([today's date])

*IMPACT*
*CAUSE*
*FIX*
*STATUS*
*NOT AN ISSUE*   ← optional
```

- **Header:** emoji for the vibe (🔧 fix, 🚀 ship, 🔍 investigation); team defaults to **Data Team**.
- **IMPACT:** blast radius in business terms: who, how many, how long, and what was *not* affected. Show one code block of real evidence, annotated with `←`. Must stand alone: readers may stop here.
- **CAUSE:** the mechanism, not the symptom. Prefix a hypothesis with "I believe:".
- **FIX:** what was done and whether it is live (`Live in prod (PR #291)`, `Merged to dev, not deployed`, `PR open, needs review @person`), plus a minimal snippet of the mechanism.
- **STATUS:** where it stands now; give a trend with numbers when recovering; name the top remaining item.
- **NOT AN ISSUE:** what you checked that is correct behaviour, one line each, so nobody re-investigates it. Omit when nothing was ruled out.
- No defect (pure ship): IMPACT = what it enables, CAUSE = the gap behind it, FIX = what shipped; drop NOT AN ISSUE.

## Comms traps

1. **A stale timestamp is not business absence.** Write what is true of the pipeline ("updates were queued, not applied; the stores kept sending"), not "stores had no activity".
2. **Queued is not lost.** Say explicitly when nothing was lost.
3. **Bound the damage.** State what was *not* affected.
4. **Merged is not live.** Verify the deploy state and say which you verified.
5. **Neither inflate nor bury.** No "critical" unless the numbers carry it; no 14-day outage in a subordinate clause.

## Example report

````
🔧 *Data Team* (2026-08-11)

*IMPACT*
Realtime inventory updates for 12 clients (fredfelia, apol, essentialbag, +9) were queued but not applied for 14 days, Jul 28 15:37Z until today. The stores kept sending normally and nothing was lost. Daily batch was unaffected, so app stock was stale intraday, never missing.
```
PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG
1          2535030         2535030              0
2          1430673         1813446         382773   ← wedged since Jul 28
```

*CAUSE*
`fitnesshealth` was enabled for realtime before its database existed. The consumer treated `database "fitnesshealth" does not exist` as retryable and rewound to the same offset forever (9,644 failures). Messages are keyed by client, so all 12 clients on partition 2 froze.

*FIX*
Live in prod (PR #291), verified in the running container. "Database does not exist" is now non-retryable, with a 50-failure cap as backstop.
```
skip_reason = _nonretryable_skip_reason(exc)                 # 3D000 → permanent
if skip_reason is None and consecutive_failures >= _MAX_CONSECUTIVE_FAILURES:
    skip_reason = "failure_cap"
```

*STATUS*
Lag 382,773 → 14,281, caught up within the hour. Still open: no alerting on consumer lag, which is why this lasted 14 days.

*NOT AN ISSUE*
The Aug 8 timestamps were the replay position, not a data gap; replayed events older than the daily batch are correctly rejected by the monotonic guard (`repository.py:198`).
````
