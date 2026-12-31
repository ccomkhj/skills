# Brief

One Linear comment, at most 500 words and 5 questions. The reader decides from it, and a grilling session starts from it.

- It goes out under the user's name, so the first line says an agent wrote it. The next run also finds that line to skip the ticket: keep it exact.
- Approaches differ in kind (where it lives, what it changes, how much it takes on), not in detail. If only one is sensible, give one and say what rules out the obvious alternative.
- Say what you read and what you infer. An inference stated as fact sends the whole session the wrong way.
- Hours are for planning the week: the user's hands-on hours with a coding agent, from start to a PR ready to merge, including tests, review and any data check or rollout, but not waiting for CI or people. Several PRs: split the hours per PR. Give a range built from the files, repos and migrations you saw, and name what could blow it up. If the high end is over twice the low end, a question is still open: say which one.
- Questions are the ones code can't answer: intent, priority, who is affected, what may break. With each, say what the answer changes.
- Linear is shared: no secrets, customer personal data or connection strings.

```markdown
> 🐦 Written by **HJ-Bot (ticket brief)** · <repo>@<short sha> · <YYYY-MM-DD>

**Still valid?** <yes / partly / already done>: <the evidence>

**Today**
- <what the code does now, `path/file.py:123`>

**Approaches**
| | Approach | Pros | Cons | Hours (estimate) |
|---|---|---|---|---|
| A | <one sentence> | | | <3-5 h>: <what takes the time> |
| B | | | | |

**Recommendation:** <A or B>, <3-5 h>, because <the reason that decides it>. <What would change the choice or the hours.>

**To decide**
1. <question> → <what the answer changes>

**Not checked:** <what the code couldn't show, or what you didn't open>
```
