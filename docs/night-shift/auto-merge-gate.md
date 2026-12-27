# Auto-merge or review required: the two-class PR gate

This document records the design decision behind night-shift 0.5.0, pr-review 2.0.0 and pr-classify 2.0.0: what changed, why, the evidence from real PRs, and the outside sources it rests on. It is written so the owner can accept, adjust or reject each decision.

## The decision in one paragraph

A PR gets one of two classes. **auto-merge** means a script merges it unattended, so the bar is strict. The spec, if there is one, is matched line by line. The repo's written rules hold. Every risk is proven by an independent reviewer that reproduced it itself, at the level the claim needs. There is no issue of any risk, checks are green, and the repo's policy allows it. **review required** is everything else, and each reason says whether a commit (the builder) or a person (you) can clear it. The reviewer (an LLM) builds the evidence ledger and proposes a class. A deterministic script, `gate.sh`, decides, and it is the only thing that merges. It can lower the reviewer's class but never raise it. The implementing agent's job is to make auto-merge reachable: its PR carries an Evidence section the reviewer can re-run.

## As is (before this PR)

```mermaid
flowchart LR
    A["Builder / you<br/>open PR"] --> B["pr-review<br/>(fresh session)"]
    B --> C["classifier subagent<br/>risk + evidence E1–E4"]
    B --> D["code review<br/>standards + spec"]
    C & D --> E["session verifies,<br/>picks 1 of 4 actions"]
    E -->|Merge / Review / Wait / Fix first| F["PR comment + status<br/>+ verdict.json"]
    F --> G(["a person merges<br/>(nothing merges unattended)"])
    H["/pr-classify<br/>(your session)"] --> I["fresh classifier<br/>subagent, from scratch"] --> G
```

What that produced, on the 8 PRs reviewed in the new comment format:

- **The verdict usually arrived after the merge.** product-demo #58, #59, #60 and #61 were merged 2–5 minutes after they were opened. Their reviews landed 6–20 minutes after the merge. All four comments carry "Merged before this review finished". In practice the review was a post-merge audit.
- **Merge was lenient.** It was given with unreproduced claims (⚠️ rows) and open issues. #59 got Merge with a reproduced broken documented command ("speed preview fails for a free voice") plus three other issues. #58 got Merge with five issues, a macOS CI job that never ran, and no linked spec. #61 got Merge with its main claim unproven ("the new report steps produce a clearer video": not run). nightshift #2 got Merge with "not run against a real Docker or SSH machine".
- **Four actions, but the decision collapsed to two anyway.** Wait and Review both meant "a person looks" (the old README maps Wait to `needs-human`). Fix first and Review both left the PR for someone.
- **Who decides was blurry.** The same LLM session that weighed the evidence also chose the action and set the status. Nothing deterministic stood between a persuasive PR body and a Merge verdict.
- **pr-classify re-did the work.** It started a fresh classifier from scratch even when pr-review had already judged the same head.

## To be (this PR)

```mermaid
flowchart LR
    A["Builder<br/>PR + ## Evidence<br/>(evidence.md)"] --> P["gate.sh --pre<br/>policy, paths, size"]
    P --> B["pr-review<br/>(fresh session,<br/>cannot merge)"]
    B --> L["ledger<br/>spec · rule · risk · check rows<br/>each: required level, proof, result"]
    L --> V["verdict.json<br/>proposed class + reasons"]
    V --> G{"gate.sh --final<br/>deterministic"}
    G -->|"auto-merge<br/>+ policy merge"| M(["merged, pinned<br/>to the judged SHA"])
    G -->|"auto-merge<br/>+ observe"| R(["ready: yours to merge"])
    G -->|"review required<br/>by: author"| X["builder fixes /<br/>adds evidence"] --> A
    G -->|"review required<br/>by: owner"| O(["you decide"])
    C["/pr-classify<br/>(your session)"] -->|reuses ledger<br/>for same SHA| G
```

### Who does what

| Piece | Kind | Owns | Never does |
|---|---|---|---|
| Builder (night-submit's build session, or you with `/pr`) | LLM | The change, and an `## Evidence` section: one row per spec line, risk, touched rule and check, each with a command and its output ([evidence.md](../../skills/engineering/pr-classify/references/evidence.md)) | Merge (deny rule on `*pulls/*/merge*` and `gate.sh`) |
| pr-review session | LLM, fresh context | The **ledger**. It re-runs the author's rows at the pinned head, adds the risks the author missed, checks the spec and written rules, verifies findings, and proposes a class with reasons | Merge, set a status, run the gate (deny rules) |
| `gate.sh` | bash + jq, deterministic | **The decision.** It checks the ledger against the bar and adds facts no model should judge: policy from the **base** branch, protected paths, size, live head, draft and conflict state, and checks (a red check is excused only if it is red at base too and not required). It records the status, merges with `sha=<head>`, and comments when it merges or overrules | Raise a class; use an admin override |
| pr-classify skill | LLM, in your session | Reuses pr-review's ledger for the same SHA. Adds only what it knows and the ledger couldn't, and only to lower the class. Runs the gate, then asks you only for `owner` reasons | Re-run checks the ledger already proved |
| night-shift driver | bash | Reads `gate.json`. `by: author` reasons go back to the builder as a fix attempt. Owner-only reasons end the job as `review`. Merged ends it as `merged` | Decide from an exit code or a PR comment |

The answer to "how do the two skills depend on each other" is a **shared artifact, not shared code paths**. pr-review produces `verdict.json` (the ledger), and pr-classify consumes it. Both apply the same bar ([verdict.md](../../skills/engineering/pr-classify/references/verdict.md)) through the same script. pr-classify never repeats a check whose result is in the ledger for that SHA. It can only add a reason.

### The auto-merge bar

| Condition | Why |
|---|---|
| If a spec predates the PR (linked issue or spec file), the change matches it. No spec doesn't block ([why](#changed-in-pr-classify-240-no-spec-no-longer-blocks)) | "Does it match the spec?" can't be answered against the author's own summary, so without a spec the question is skipped |
| Every ledger row `proven` by the reviewer at its required level (E3 for behavior, E4 when a runtime integration decides it) | "Has it tested all principle and problematic cases" means each case was *re-run* by someone other than the author. ☑️ "author's evidence" no longer counts toward a merge |
| At least one `spec` row | An empty ledger proves nothing |
| No issue, of any risk | Low issues were the common case in the retro (17 of 20 issues). They are cheap for the builder to fix before merge and easy to forget after. The driver now sends them back automatically |
| Checks green on the head; a red check excused only if red at base and not required | CI is its own gate; the model doesn't get to call a red check "unrelated" |
| Head unchanged, open, not a draft, merges cleanly | The merge is pinned to the SHA that was judged |
| Repo policy `.claude/auto-merge.json` on the base: `mode: merge`, within `max_changed_lines` (default 1000), no protected path | A PR can't loosen its own gate. Agent rules, CI, migrations and secrets always need a person |

## Retro: your last 8 reviewed PRs under the new gate

Method: each posted review comment was transcribed into a v2 ledger. Rows, results and issues come from the comment. The required level is my reading of the new rules, for example E4 for "runs against a real Docker machine". Then the real `gate.sh` ran read-only against live GitHub for each PR. It used their files, size, checks and branch protection, and no repo has a policy file, so all ran in observe mode. State that only exists today (merged, closed, a conflict that arose later) is left out.

| PR | Old verdict | New class | What stops auto-merge (by) |
|---|---|---|---|
| nightshift #2 | Merge | review required | `--json` never run against a real Docker/SSH machine: E4 claim proven only at E3 (author) |
| product-demo #53 | Merge | review required | `links` check red on the head but green on base's last CI run (external URLs broke later), so not excused (author). Clears once `links` is re-run red on main, or the URLs are fixed. **The only PR that would auto-merge** |
| product-demo #55 | Review | review required | 2 spec decisions (owner), 2 low issues (author), `links` (author) |
| product-demo #57 | Review | review required | 1,107 lines > 1,000 (owner), decision-log decision (owner), real-browser re-take never run (author), 1 low issue (author) |
| product-demo #58 | Merge | review required | No owner-authored spec (owner), 5 low issues (author), `test (macos-latest)` cancelled (author) |
| product-demo #59 | Merge | review required | Broken documented command + 3 low issues (author), install path never run (owner) |
| product-demo #60 | Review | review required | No owner-authored spec (owner), 3 medium issues (author) |
| product-demo #61 | Merge | review required | No owner-authored spec (owner), main claim never run (author) |

Old Merge: 5 of 8. New auto-merge: 0 of 8, and 1 once a stale external link check is resolved. This is the strictness asked for. Most of the new blockers are `author` reasons, which the night-shift fix loop now sends back to the builder instead of to you. Run in observe mode until the auto-merge verdicts it records are ones you would have merged.

The earlier readmark PRs (#2–#11, the 1.x comment format) were a seeded test set. Its two real defects, #4 (a broken import) and #8 (a migration that dropped notes), were both caught as reject. Under the new gate, both are review required with an `author` issue. #8 also touches no protected path, but its ledger row "existing notes survive the migration" is disproven. For any repo that keeps migrations under `migrations/`, the path rule would also stop it.

## What the industry does, and what was adopted

Sources are marked **[read]** when the page was fetched, or **[search]** when only a search snippet was seen from this sandbox. The proxy blocked cursor.com, openai.com, engineering.fb.com, stripe.dev, docs.github.com and arxiv.org. Treat [search] items as unverified until opened.

| Norm | Adopted as | Sources |
|---|---|---|
| The reviewer never approves; approval is a separate policy step | The session can't merge or set status; `gate.sh` decides | Anthropic Code Review: "It won't approve PRs — that's still a human call" ([blog, 2026-03-09](https://claude.com/blog/code-review)) [read]; "By itself, a review doesn't approve or block your pull request" ([docs](https://code.claude.com/docs/en/code-review)) [read]; claude-code-action: "Claude cannot approve pull requests" ([capabilities](https://github.com/anthropics/claude-code-action/blob/main/docs/capabilities-and-limitations.md)) [read]; PR Steward "is designed not to approve or merge pull requests" ([docs](https://code.claude.com/docs/en/pr-steward-security)) [read]; GitHub Copilot coding agent can't approve or merge its own PRs ([docs](https://docs.github.com/en/copilot/concepts/agents/coding-agent/about-coding-agent)) [search] |
| Deterministic rules sit outside the model | `gate.sh`: paths, size, checks, head, policy; model output is one input | Claude Approvals: a policy file sets approvers per path, the model enters only as a classifier in a condition ([docs](https://code.claude.com/docs/en/approvals)) [read]; Claude Code best practices: "For a rule you don't want left to Claude's judgment, use a hook" ([docs](https://code.claude.com/docs/en/best-practices)) [read]; Renovate/Dependabot automerge only patch updates on green CI [search]; Meta's Diff Risk Score gates the risky tail, the model restricts, never approves ([eng blog, 2025-08-06](https://engineering.fb.com/2025/08/06/developer-tools/diff-risk-score-drs-ai-risk-aware-software-development-meta/)) [search] |
| Policy read from the base branch, never the PR | `.claude/auto-merge.json` at `ref=<base>` | Code Review's REVIEW.md "is read from the base branch … never from the pull request's own changes" [read]; Approvals policy on the default branch [read] |
| Sensitive paths always need a person | Default protected list, extendable never shrinkable | Approvals starter policy: `.claude/` and policy files need people [read] |
| Evidence is the command and its output, not a claim | `## Evidence` rows; reviewer re-runs them; `author`-only rows block | Claude Code best practices: "ask Claude for evidence: the command it ran and its output … 'All tests pass' on its own tells you very little" [read]; OpenAI Codex "provides verifiable evidence of its actions through citations of terminal logs and test outputs" ([2025-05-16](https://openai.com/index/introducing-codex/)) [search] |
| Author and reviewer are independent | Fresh headless session, own clone, pinned SHA | Best practices: review "by someone who didn't write the code … a fresh subagent" [read]; Uber uReview uses a separate grader model ([2025-08-12](https://www.uber.com/blog/ureview/)) [search]; GitHub: the assigner doesn't count toward approvals [search] |
| CI is its own gate | Gate reads check runs itself; red is red unless red at base and not required | Approvals: "A condition can't read CI results, so keep CI as its own required check" [read]; Stripe Minions: every agent PR passes CI before review ([stripe.dev](https://stripe.dev/blog/minions-stripes-one-shot-end-to-end-coding-agents)) [search] |
| A missing or errored verdict is not a pass | No verdict, stale verdict, unknown class → review required | Code Review gate script: a missing severity line → "Treat that as no verdict rather than as zero findings" ([docs](https://code.claude.com/docs/en/code-review-pull-requests)) [read]; Cursor Bugbot: cancelled runs no longer satisfy a required check [search] |
| A new push invalidates the verdict | Verdict keyed to the SHA; merge sent with `sha=` | GitHub dismisses Copilot approvals on new commits [search]; SLSA source track re-review [search] |
| Unattended merge is opt-in, rolled out in observe mode | No policy file = observe | Claude Approvals `mode: observe` before `enforce` [read]; Approvals warns: "If you use GitHub auto-merge … with a policy that doesn't require a person's approval, a change can merge without anyone acting" ([docs](https://code.claude.com/docs/en/approvals-github-rules)) [read] |
| Precision over recall in review findings | Only verified issues; verify step kept | OpenAI optimises precision first ([alignment.openai.com](https://alignment.openai.com/scaling-code-verification/)) [search]; Code Review verifies findings before posting; fewer than 1% are marked incorrect ([blog](https://claude.com/blog/code-review)) [read] |
| LLM approve/reject is unreliable, so default to review | Strict bar; gate can only lower | Approve/reject accuracy at best 68.5% in one study (arXiv 2505.20206) [search, unverified] |

Where this design goes **further** than the vendors: none of Anthropic, Cursor or OpenAI documents a path where an LLM's review alone merges a PR. Claude Approvals can reach "no person needed" only through `seats: 0`, and its docs warn about exactly that. This design gets there by never letting the model's opinion be enough. The merge needs a reproduced ledger, green CI, a base-branch policy and a SHA pin, all checked by a script. That is the defensible version of what you asked for, but it is still more permissive than the documented vendor defaults. Hence observe mode by default, and a per-repo opt-in.

## What an independent review of this change found, and what was fixed

Before opening this PR, the diff went to a fresh reviewer that had not seen this session, with the brief "find ways the gate merges what it shouldn't". It found five real problems. Each one is now fixed and has a test.

| Finding | Fix |
|---|---|
| A malformed ledger merged. jq errors in the consistency check were swallowed, so `spec` as a string, string rows, or a numeric level next to a **high** issue all came out auto-merge | Every field the gate reads is type- and value-checked first, and a jq failure is itself a reason. 9 tests |
| The gate trusted `pin.json`, which the review session can write. Pointing `base_ref` at a branch with a permissive policy merged into the real base | The PR URL and head are arguments from run.sh, the base branch comes from live GitHub, and pin.json is not read. A `gate.json` the session leaves behind is deleted before `--final` |
| The night-shift `merged` end state was unreachable. After the gate merged, the driver saw "no open PR" and resumed the builder | The driver looks for a merged PR on the branch first. A merged PR ends the job and is never rebuilt |
| A required check that never reported counted as green, and an admin token can merge past required checks | The gate reads required checks from branch protection and rulesets, and blocks until each one has reported green |
| A hook in the PR's own `.claude/settings.json` could run in the review session with your credentials, and merges via GraphQL or ref moves were not denied | The review session starts with `--setting-sources user`, so the PR's project settings never load. More deny patterns were added |

Residual risk, stated plainly. Deny rules are pattern matches, an accident guard and not a boundary. The review session still runs `gh` with your login, and the PR's `CLAUDE.md` is still read as instructions, which is a prompt-injection surface. What makes this tolerable is that the session's output is only data (`verdict.json`) that the gate validates, and the gate only merges a SHA-pinned head that passed checks it read itself. A test session confirmed that a subagent inherits the session's deny rules and that a hook in the project's settings doesn't load. It covered one deny rule and one hook. A repo-scoped token for the review session, as the build already has, is the next step if you want a real boundary.

## Decisions for you

1. **A PR body is never a spec.** Decided: still true, but a missing spec no longer blocks ([2.4.0](#changed-in-pr-classify-240-no-spec-no-longer-blocks)).
2. **Low issues block.** The alternative is to allow lows and list them as follow-ups. In the retro that would have let #58 and #59 through with doc drift and a broken command. Recommendation: keep it. The driver sends them back to the builder for free.
3. **Size limit 1000 changed lines.** A default. product-demo feature PRs run 600–1100. Set `max_changed_lines` per repo, or 0 to disable.
4. **Default protected paths** include `AGENTS.md`/`CLAUDE.md`. In this skills repo almost nothing is protected (skills are `SKILL.md`). If this repo opts in, consider adding `*/SKILL.md`, since skills are its "code".
5. **Which repo goes first.** Suggest product-demo in observe mode. It has CI, issues for night jobs, and the most reviewed history. Create `.claude/auto-merge.json` with `{"mode": "observe"}` (the same as no file) and flip it to `merge` after a week of agreeing verdicts.

## Changed in 0.6.0, after replaying past PRs

Seventeen replays of 12 real PRs from a private repo, nothing posted: five on 0.5.0, five on 0.5.1, seven on 0.6.0. The gate said review required every time. In the last run the only reason was that the PR is already merged, so an open PR would have been auto-merge. That PR changes one sentence.

**Rules that blocked for the wrong reason.** The first three make auto-merge easier to reach.

| Rule | What replays showed | Now |
|---|---|---|
| "A spec the owner wrote" | "Owner" is undefined where several people write issues. An issue by the PR's own author passed on one PR and failed on another | What matters is that the requirements predate the PR (`written_before_pr`), so they can't describe what was built |
| Anything a person must accept is a `decision` | Reviewers asked about what the spec already asks for, and about what the base already does | Only what the change introduces and the spec leaves open |
| Every requirement the spec names is a row | What caused an alert, and a data run after the deploy, can't be proven at any head | Follow-ups: listed, never blocking |
| A `gap` names what is missing | One row said a model test could not be run, but not why. The replay setup had broken the tool the reviewer tried | A `gap` also names what was tried |

**Bugs.**

| Seen | Now |
|---|---|
| A finished review left 4.2 GB of its own copies on disk | run.sh removes every directory in the run dir when done, and directories in any run dir untouched for a week |
| The gate waited for, and complained about, mergeability on merged PRs, which GitHub never computes | Skipped for a closed PR |
| The reviewer listed "already merged" as its own blocker in 3 of 5 runs | PR state is the gate's to say |

**Does it let a bad PR through?** One replayed PR had shipped a bug that was fixed later. The reviewer reproduced that bug as a high issue without seeing the fix. Another was an incomplete fix. The reviewer named the missing part, but it had read the follow-up PR, so that one proves little.

**Did 0.6.0 lose anything?** Four PRs ran on both an earlier version and 0.6.0. No issue was lost, except a narrow-window layout issue that the repo's desktop-only rule excludes.

**Looked at and left alone.**

- Effort doesn't follow size: five compiler flags took 20 minutes. A review averages 10 to 13 minutes on every version.
- Verdicts vary between runs of the same PR. With one run per version, a difference can be chance.
- What usually stops auto-merge is an open issue or missing proof, not a missing reviewer.

**Remaining risk.** The reviewer, not the gate, judges whether the spec predates the PR, and an author can write criteria just before opening it. The reviewer also sets the level of proof a row needs. The one PR that would have auto-merged needed E4 in two earlier runs and E3 in the last, where the proof was two simulated runs per side. A replay sees later history and today's issue text, so it can flatter the reviewer. The replays on 0.5.1 and 0.6.0 also kept reviewers from starting Claude for their own tests, so some gaps there may be the setup's fault.

## Changed in pr-review 2.5.0: a simpler review

| Before | Now | Why |
|---|---|---|
| Classifier, standards and spec subagents always ran, plus experts by diff | The session is the classifier and picks every subagent from experts.json, with a reason for each it leaves out | A one-word README fix doesn't need three readings |
| run.sh took over dead runs through its own protocol and hid old comments | A pid file | The log of 61 reviews shows no takeover. Restarting on a push stays: it first fired on the PR that was about to remove it |
| Intruder asked only about documented access boundaries | It also covers injection, secrets, server-side requests and the rest of a [security checklist](../../skills/engineering/pr-review/references/checklists/security.md) | No expert looked for them. The list is a copy, not a skill run from another repo, which would bring its own agents and output format and could change under us |

The cost: an auto-merge can now rest on the session's reading alone, if it gives reasons for skipping everyone. Only intruder can't be skipped, when an auth path changed.

## Changed in pr-classify 2.4.0: no spec no longer blocks

A missing spec is treated like a diff with no security code: that reviewer is skipped, and nothing is blocked. Before, a PR asked for in chat waited for the owner to confirm their own request (app_frontend #2031). The cost: in a repo set to `merge`, a misread request can merge unseen.

## Not done yet

- No real unattended merge has happened. Every repo is in observe mode. The gate is proven on stubs (`tests/night-shift/gate_test.sh`) and read-only against the 8 real PRs above.
- The replays ran the 2.x review end to end with every GitHub write captured. The first live run that posts should still be watched.
- The ledger's `required` level is set by the reviewer. The gate checks consistency (proof ≥ required) but not whether "E3" was the right requirement. A reviewer that under-states requirements is the remaining soft spot. Watch for it in observe mode.
