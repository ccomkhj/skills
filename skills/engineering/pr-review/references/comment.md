# PR comment

Readers skim, so everything above the fold is a table: one row per ledger claim, with how it was proven and what came out. The reasons come first, because they are what someone acts on. Reasoning sits in collapsed sections. The receipt line is what `run.sh` looks for; without it the run counts as failed. Use the full 40-character head SHA.

Everything here is posted from a person's account, under their name and photo. So every post, inline issues and replies included, opens with a line that says an AI agent wrote it: a reader, or a notification that shows only the first line, must not mistake it for that person's own words.

```markdown
<!-- pr-review:<head SHA> -->
> 🐦 Written by **HJ-Bot (AI reviewer)**

## Review Report
<sub>Fresh context · only evidenced issues raised · <the gate decides and merges | observe mode: nothing merges unattended></sub>

### <🚀 Auto-merge | 👀 Review required> · `<sha7>`
<1 sentence: auto-merge → what was proven; review required → what stops it>

**<🔴 | 🟠 | 🟡 | 🟢> Risk** <high | medium | low | none found> · **📈 Gain** <high | medium | low>: <what gets better, ≤ 8 words> · **🧪 Proven** <N> of <M> claims · **🔧 Left** <N fixes, N decisions | nothing> · **↩️ Undo** <easy | hard | impossible>: <why, ≤ 8 words>

**Reviewers**
- ✅ **Finished:** <expert>, <expert>
- ❌ **<expert>:** failed, <why>
- ❔ **<expert>:** unknown, <why>
- ⏭️ **<expert>:** <why this diff leaves it nothing to do>

<review required only>
**To auto-merge**

🔧 **Author, riskiest first**
- [ ] <🔴 | 🟠 | 🟡 | ⚠️> **<what a commit must add or fix>.** <what goes wrong otherwise> (<issue N | claim N>)

🙋 **Owner, <N> question<s>**
- [ ] **<the decision, as a question>** <why it is open>. <what each answer leads to>

<stale only>
> [!WARNING]
> Stale: reviewed `<sha7>`, the PR head is now `<sha7>`. Review the new head: `/pr-review <url>`

<merged only>
> [!NOTE]
> Merged before this review finished. <Nothing found calls for a follow-up | The reasons above are follow-ups | Revert or fix forward: issue N>.

| | Must hold | Proof | Result |
|---|---|---|---|
| 1 | <spec, rule or risk, as an outcome for users or data, ≤ 12 words> | <read source | traced | ran code | ran app | unproven> | <✅ | ☑️ | 🙋 | ⚠️ | ❌> <≤ 10 words> |
| ✓ | Checks | <local run | none> | <✅ | ⚠️ | ❌> <≤ 10 words> |

| | Risk | Where | Issue | Found by |
|---|---|---|---|---|
| 1 | <🔴 high | 🟠 medium | 🟡 low> | <[`path:line`](inline comment URL) | `path:line`> | <what breaks, ≤ 15 words> | <found_by> |

<no issues> No issues: <M> candidates checked, none proven wrong.

<details><summary><b>Evidence</b></summary>

**Spec**: <source | none provided>

**1. <claim>**: <what was run or read, expected and actual, counts and code names, and any gap. For a row from the author's Evidence section, whether it reproduced>

**Checks**: <each check and its result; a failure also seen at base says so>

**Follow-ups**: <what is left after the merge or about the past, and who does it; omit if none>

</details>

<details><summary><b>Issue details</b> (<N>)</summary>

**1. <short title>** · `<path:line>` · found by <found_by>

<what is wrong> → <what it does to this service>

**Evidence** (<reproduced | contradicted | traced>): <the evidence, per the verdict rules>

</details>
```

- Rows are the ledger, in its order: spec, rule, risk, then checks. Proof is the evidence level in plain words (E1 read source, E2 traced, E3 ran code, E4 ran app): the author may not know the levels. Proof says only what the reviewer itself did.
- Result marks map to ledger results: ✅ proven, ☑️ author (holds on the author's evidence, not reproduced: name whose), 🙋 decision (name it), ⚠️ gap (name what is missing), ❌ disproven. Only ✅ counts toward auto-merge, so any other mark has a line under **To auto-merge**.
- The **To auto-merge** list is `reasons` from verdict.json, plus the `eligibility.json` reasons (policy, protected paths, size). It is the checklist that turns this PR into an auto-merge, so a builder can work through it. A merged PR gets the note, not a list item.
  - Each line adds what the tables don't: the order to work in, what happens if it is left, and for an owner what each answer changes. Without that, nobody can tell a one-word fix from a real defect.
  - Small wording fixes may share one line that names every issue it covers. ⚠️ marks a missing proof rather than an issue. Leave out a group that has no lines.
- The grading line lets a reader decide in seconds whether to read on, so it counts instead of scoring: no overall score. Risk is the highest risk among the issues, Proven counts the ✅ rows among the numbered claims (Checks excluded), and Left counts what `reasons` and `eligibility.json` still ask for, before any lines are merged. Gain is the reviewer's judgment, so it always says what improves. Undo appears only when the diff changes stored data or a schema: any other merge can simply be reverted.
- Rows say outcomes, not code: someone who hasn't read the diff must follow the table. Code names, counts and paths go in Evidence.
- The **Reviewers** list is on every comment, stale and merged ones too: a verdict is worth less when a reviewer didn't run, and the reader can't see that otherwise. Copy each status and `why` from `reviewers` in verdict.json. `unknown` stays unknown, never finished. Leave out a bullet nobody belongs to.
- Found by is the issue's `found_by`, with the names and the credit rule in [verdict-json.md](verdict-json.md). It shows the author which kind of reading caught the problem. A reviewer that isn't finished never appears there.
- Link `path:line` to the issue's inline comment when there is one (`html_url` from the posted review's comments).
- Plain sentences, no internal shorthand. Dropped and unresolved candidates stay in `<run dir>/candidates.md`.
- The gate runs after this comment. If it disagrees (the head moved, a check turned red, GitHub refused the merge), it posts its own short comment, so this one never has to be edited.
