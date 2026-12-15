# PR comment

Readers skim: the verdict and the list of issues fit on one screen; the reasoning and evidence sit in collapsed sections for whoever wants to check it. The first line is the receipt `run.sh` looks for; without it the run counts as failed. Use the full 40-character head SHA.

```markdown
<!-- pr-review:<head SHA> -->
### <Merge | Review | Wait | Fix first> · `<sha7>`
<reason and specific next step per verdict.md>

**Safety assumption** — <what must hold>
**Evidence** — <E1–E4 or unproven, concrete result and any gap>
**Checks** — <CI or local results on this head>

<stale only>
> [!WARNING]
> Stale: reviewed `<sha7>`, the PR head is now `<sha7>`. No status set. Review the new head: `~/.claude/skills/pr-review/scripts/run.sh <url>`

| | Risk | Where | Issue |
|---|---|---|---|
| 1 | <🔴 high | 🟠 medium | 🟡 low> | <[`path:line`](inline comment URL) | `path:line`> | <short title: what breaks, ≤ 15 words> |

<no issues> No issues: <M> candidates checked, none proven wrong.

<details><summary><b>Issue details</b> (<N>)</summary>

**1. <short title>** · `<path:line>` · found by <lens(es)>

<what is wrong> → <what it does to this service>

**Evidence** (<reproduced | contradicted | traced>): <the evidence, per the verdict rules>

</details>

<sub>Fresh-context review by pr-review · only evidenced issues are raised · report only, nothing was merged</sub>
```

- Lens = classifier, standards or spec: it shows the author which kind of reading caught the problem.
- Link `path:line` to the issue's inline comment when there is one (`html_url` from the posted review's comments), so the table leads straight to the code.
- Plain sentences, no internal shorthand: the author may not know the verdict rules.
- Dropped and unresolved candidates stay in `<run dir>/candidates.md`.
