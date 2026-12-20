# PR comment

Readers skim, so everything above the fold is a table: one row per claim, with how it was proven and what came out. A failed assumption is then visible without reading prose. The reasoning sits in collapsed sections for whoever wants to check it. The receipt line is what `run.sh` looks for; without it the run counts as failed. Use the full 40-character head SHA.

The comment is posted from a person's account, so its first visible line names the bot and says it is an AI agent: a reader must not mistake it for that person's own review.

```markdown
<!-- pr-review:<head SHA> -->
## 🐦 HJ-Bot Review Report
<sub>AI review agent · fresh context, only evidenced issues raised · nothing was merged</sub>

### <✅ Merge | 👀 Review | ⏳ Wait | ⛔ Fix first> · `<sha7>`
<why this verdict, 1 sentence; for Merge with ☑️ or ⚠️ rows, say why each doesn't block>

<only if there are follow-ups>
**Next**
- [ ] <one concrete step: what to run or change, and when (before / after merge)>

<stale only>
> [!WARNING]
> Stale: reviewed `<sha7>`, the PR head is now `<sha7>`. No status set. Review the new head: `~/.claude/skills/pr-review/scripts/run.sh <url>`

<merged only>
> [!NOTE]
> Merged before this review finished. <Nothing found calls for a follow-up | The issues below are follow-ups | Revert or fix forward: issue N>.

| | Must hold | Proof | Result |
|---|---|---|---|
| 1 | <one safety assumption per row, as its outcome for users or data, ≤ 12 words> | <read source | traced | ran code | ran app | unproven> | <✅ | ☑️ | 🙋 | ⚠️ | ❌> <≤ 10 words; ☑️ names whose evidence, 🙋 the decision, ⚠️ what is missing> |
| ✓ | Checks | <CI | local run | none> | <✅ | ⚠️ | ❌> <≤ 10 words> |

| | Risk | Where | Issue |
|---|---|---|---|
| 1 | <🔴 high | 🟠 medium | 🟡 low> | <[`path:line`](inline comment URL) | `path:line`> | <short title: what breaks, ≤ 15 words> |

<no issues> No issues: <M> candidates checked, none proven wrong.

<details><summary><b>Evidence</b></summary>

**1. <assumption>**: <what was run or read, expected and actual, counts and code names, and any gap>

**Checks**: <each check and its result; a failure also seen at base says so>

</details>

<details><summary><b>Issue details</b> (<N>)</summary>

**1. <short title>** · `<path:line>` · found by <lens(es)>

<what is wrong> → <what it does to this service>

**Evidence** (<reproduced | contradicted | traced>): <the evidence, per the verdict rules>

</details>
```

- Proof is the evidence level of [verdict.md](../../pr-classify/references/verdict.md) in plain words (E1 read source, E2 traced, E3 ran code, E4 ran app): the author may not know the levels. Proof says only what the reviewer itself did.
- Result marks, so a good sign never reads as a warning:
  - ✅ holds, proven by the reviewer.
  - ☑️ holds on the author's evidence, not reproduced. Name it ("author's prod run"); a pending re-check goes in Next.
  - 🙋 holds, but a person must decide (scope, intent, accepted exposure). It gates the verdict as **Review** per verdict.md, unless the owner's decision is on record: then cite it and use ✅.
  - ⚠️ proof missing or partial: a real gap.
  - ❌ disproven.
- A ☑️ or ⚠️ under ✅ Merge without a reason in the verdict line reads as a contradiction, so the verdict line carries it.
- Rows say outcomes, not code: someone who hasn't read the diff must follow the table. Code names, counts and paths go in Evidence.
- Next is a checklist so follow-ups aren't lost in the verdict sentence. Omit it when there are none.
- Lens = classifier, standards or spec: it shows the author which kind of reading caught the problem.
- Link `path:line` to the issue's inline comment when there is one (`html_url` from the posted review's comments), so the table leads straight to the code.
- Plain sentences, no internal shorthand: the author may not know the verdict rules.
- Dropped and unresolved candidates stay in `<run dir>/candidates.md`.
