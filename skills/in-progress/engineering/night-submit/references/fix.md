The check passes, but an independent review of the PR found what stops it from merging unattended: issues, failing checks, or claims it could not reproduce. The reviewer saw only the PR and the spec issue, never this session.

{{WHY}}

Verify each point against the code before changing anything. Fix what is real, on the same branch and the same PR. Where the review lacks evidence, add it: a test that fails at base and passes now, a reproduction it can run, and the row in the PR body's Evidence section. Arguing a point in prose proves nothing to the next reviewer. Where the review is wrong, or asks for something the spec does not, change nothing for it and log why in {{JOB}}/decisions.md. The driver then runs the check on the new head and starts a fresh review, so stop once the fixes are pushed.
