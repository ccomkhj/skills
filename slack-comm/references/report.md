# Report: what broke, why, and whether it is fixed

Many readers stop after the first line, so it carries the verdict: is it broken,
for whom, and is it over?

```
[verdict in 1-2 sentences]

**What happened:** [what people saw, since when]
**Why:** [the mechanism, not the symptom]
**Impact:** [who, how many, how long, and what was not affected]
**Fix:** [what was done, its real state, PR link]
**Next:** [what is open, who does it, by when]
```

- Drop any line that adds nothing. Merge two when one sentence covers both.
- Numbers beat adjectives: "12 shops, 14 days", not "several shops for a while".
- Add a log line or data row only when it proves the point.
- Checked something that looked wrong but is correct? Say so in one line, so nobody
  investigates it again.

## Traps

1. **A stale timestamp is not business absence.** "Updates were queued, not applied;
   the shops kept sending", not "the shops had no activity".
2. **Queued is not lost.** Say so when nothing was lost.
3. **Merged is not live.** Write `live in prod`, `merged, not deployed` or `PR open`.
4. **Neither inflate nor bury.** No "critical" unless the numbers carry it, and no
   14-day outage in a subordinate clause.

## Example

```
Fixed and live: stock updates for 12 shops were delayed for 14 days. Nothing was lost.

**What happened:** since 28 July, live stock updates were queued but not applied. The shops kept sending normally.
**Why:** one new shop had no database yet. The consumer retried that message forever and blocked every shop behind it.
**Impact:** stock was out of date during the day. The nightly update still ran, so it was never more than a day old.
**Fix:** a missing database is now skipped instead of retried. Live in prod ([app#123](url)).
**Next:** we have no alert for a growing queue, which is why this took 14 days to notice. I'll add one this week.
```
