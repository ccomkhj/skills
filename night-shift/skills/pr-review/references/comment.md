# PR comment

Readers skim, so everything above the fold is a table: one row per claim, with how it was proven and what came out. A failed assumption is then visible without reading prose. The reasoning sits in collapsed sections for whoever wants to check it. The first line is the receipt `run.sh` looks for; without it the run counts as failed. Use the full 40-character head SHA.

```markdown
<!-- pr-review:<head SHA> -->
### <✅ Merge | 👀 Review | ⏳ Wait | ⛔ Fix first> · `<sha7>`
<reason and specific next step per verdict.md, ≤ 2 sentences>

<stale only>
> [!WARNING]
> Stale: reviewed `<sha7>`, the PR head is now `<sha7>`. No status set. Review the new head: `~/.claude/skills/pr-review/scripts/run.sh <url>`

<merged only>
> [!NOTE]
> Merged before this review finished. <Nothing found calls for a follow-up | The issues below are follow-ups | Revert or fix forward: issue N>.

| | Must hold | Proof | Result |
|---|---|---|---|
| 1 | <one safety assumption per row, ≤ 15 words> | <read source | traced | ran code | ran app | unproven> | <✅ | ❌ | ⚠️> <concrete result or gap, ≤ 15 words> |
| ✓ | Checks | <CI | local run | none> | <✅ | ❌ | ⚠️> <results on this head> |

| | Risk | Where | Issue |
|---|---|---|---|
| 1 | <🔴 high | 🟠 medium | 🟡 low> | <[`path:line`](inline comment URL) | `path:line`> | <short title: what breaks, ≤ 15 words> |

<no issues> No issues: <M> candidates checked, none proven wrong.

<details><summary><b>Evidence</b></summary>

**1. <assumption>**: <what was run or read, expected and actual, and any gap>

**Checks**: <each check and its result; a failure also seen at base says so>

</details>

<details><summary><b>Issue details</b> (<N>)</summary>

**1. <short title>** · `<path:line>` · found by <lens(es)>

<what is wrong> → <what it does to this service>

**Evidence** (<reproduced | contradicted | traced>): <the evidence, per the verdict rules>

</details>

<sub>Fresh-context review by pr-review · only evidenced issues are raised · report only, nothing was merged</sub>
```

- Proof is the evidence level of [verdict.md](../../pr-classify/references/verdict.md) in plain words (E1 read source, E2 traced, E3 ran code, E4 ran app): the author may not know the levels.
- ✅ holds, ❌ disproven, ⚠️ holds with a gap or unproven. A ⚠️ or ❌ row names what is missing, so the next step can be read off the table.
- Lens = classifier, standards or spec: it shows the author which kind of reading caught the problem.
- Link `path:line` to the issue's inline comment when there is one (`html_url` from the posted review's comments), so the table leads straight to the code.
- Plain sentences, no internal shorthand: the author may not know the verdict rules.
- Dropped and unresolved candidates stay in `<run dir>/candidates.md`.
