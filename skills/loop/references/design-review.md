# Independent design review

Run this review before the user approves the spec. Use a fresh, read-only
subagent. Do not use the authoring session or a resumed reviewer. If no
subagent is available, stop and tell the user. Do not silently replace the
review with a self-check.

## Review scope

Before dispatch, copy the draft to a new, read-only snapshot under `.loop/`.
Compute its Git blob hash with `git hash-object --no-filters -- <snapshot>`.
Check that the original has the same hash. Give the reviewer the snapshot path
and hash, the worktree and revision, the relevant user decisions, and the paths
it needs to start. If the reviewer can hash files, ask it to check the snapshot
before and after reading it. Otherwise, the supervisor performs both checks and
records that fact in the report. Ask the reviewer to identify the snapshot it
read, inspect the live codebase, and review all three sections:

- `## Product spec`: user need, scope, constraints, trade-offs, and open decisions.
- `## Behaviour criteria`: observable behavior, boundaries, failures, and coverage.
- `## Technical spec`: validity, structure, dependency direction, interfaces,
  ownership, organization, readability, and testability.

Ask the reviewer to check the plan for a verification path for each behavior.
Ask it to challenge the design, not just the document format. It should cite
source paths and lines, distinguish verified facts from assumptions, and report
blockers and other findings separately. It must not edit files or launch more
agents.

The reviewer checks, at minimum:

- Each component has a clear responsibility and an explicit scope.
- A boundary separates policy from infrastructure when that reduces coupling.
- The design follows the project's module layers and existing conventions.
- An existing interface is reused when it fits. A new abstraction has a reason;
  generic interfaces and repositories are not mandatory by default.
- The spec names relevant alternatives, their trade-offs, and affected callers.
- External dependencies, failures, freshness, concurrency, and partial results
  have explicit behavior when they apply.
- Tests can exercise the policy independently and verify the production-facing
  flow with real in-repository collaborators.

## Resolve findings and record evidence

Show the findings to the user. Resolve each blocker before approval. For other
findings, record the resolution or explain why they do not apply. If a finding
requires a product decision, ask the user. If the spec changes, run a fresh
review of the revised spec. Do not record a passing review for an earlier
version of the file.

After the reviewer returns, check that both the snapshot and the original
still match the hash captured before dispatch. If either changed, the reviewer
read a different snapshot, or the reviewer reported a different hash, discard
the review and start again with a fresh subagent.

Save a JSON record under `.loop/`. Set `specHash` to the hash captured before
dispatch. Use the fresh subagent's run or session ID as the reviewer. Summarize
the findings and their disposition; a separate report may hold the detailed
evidence.

```json
{
  "status": "pass",
  "reviewerType": "subagent",
  "reviewer": "reviewer-run-id",
  "specHash": "git-blob-hash-of-the-reviewed-spec",
  "scope": ["product-spec", "behaviour-criteria", "technical-spec"],
  "unresolvedBlockers": 0,
  "summary": "Reviewed the product and technical design; no blockers remain."
}
```

After the user approves the spec, pass this record with `--review-file` to
`loop gate-pass 1`. The CLI validates private snapshots of the record and spec,
checks that the reviewed sections exist, and pins both hashes. It cannot prove
that the reviewer was a fresh subagent or that the claimed scope was reviewed.
The supervising session must ensure those facts and show the findings to the user.
