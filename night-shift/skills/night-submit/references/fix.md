The check passes, and an independent review of the PR asks for fixes before it can merge. The reviewer saw only the PR and the spec issue, never this session.

{{WHY}}

Verify each point against the code before changing anything. Fix what is real, on the same branch and the same PR. Where the review is wrong, or asks for something the spec does not, change nothing for it and log why in {{JOB}}/decisions.md. The driver then runs the check on the new head and starts a fresh review, so stop once the fixes are pushed.
