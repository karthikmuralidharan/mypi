# Independent code review

After each implementation round, use a fresh, read-only subagent to review the
code. Start a new context. Do not resume a prior reviewer or fork the author's
session. Do not reuse the design-review context. If a fresh subagent is not
available, stop and tell the user.

## Scope

Copy the approved spec to a new, read-only snapshot. Capture its Git blob hash
before dispatch and check that the approved original has the same hash. Give
the reviewer that snapshot and hash, the worktree, full commit SHA, and exact
diff range. Pin the base and head to commit SHAs. Use the PR's merge base, or
the base before the whole implementation when no PR exists. Do not review only
the latest fix. Include that full range in the review report. Before making the
diff, verify the repository is not shallow and has no replacement refs or
legacy grafts. If it does, stop and ask the user how to obtain a clean history.

Give the reviewer a committed diff for that range. Confirm it can read the
committed code and tests at the reviewed head. If its tools cannot read Git,
provide read-only snapshots of the relevant committed files. Provide further
committed context if it asks. If the reviewer cannot inspect the committed
changes and relevant code, stop rather than record a pass. If the reviewer can
hash files, ask it to check the spec snapshot before and after reading it.
Otherwise, the supervisor performs both checks and records that fact in the
report. Ask the reviewer to identify the snapshot it read. Do not count
uncommitted changes as part of the reviewed commit. It must review:

- Behavior against the approved product spec and criteria.
- The technical design, module boundaries, dependency direction, and safety.
- Failure handling, concurrency, data integrity, and compatibility when relevant.
- Code organization, readability, and whether abstractions earn their place.
- Test coverage and production-facing verification of the behavior.

Ask for findings by severity, with paths, lines, and a clear scenario. Ask it to
separate verified defects from assumptions. The reviewer must not edit files or
launch more agents. Show its findings to the user.

## Resolve and record

Resolve blockers and other actionable findings. Explain any finding that does
not apply or requires a user decision. If a fix changes the reviewed commit,
start a new subagent to review the new final commit. Do not claim that a review
of an earlier head covers it. After review, check that both the snapshot and
approved spec still match the hash captured before dispatch, and that the
reviewer identified that snapshot and the reviewed base and head. If the
reviewer reported a hash, it must match. If the spec changed, obtain the
required design review and approval again.

Save a passing record under `.loop/` using the reviewed base and head commit
SHAs and the Git blob hash of the approved spec. Set `reviewer` to the fresh
subagent's run or session ID. Summarize the review and its findings; keep detailed findings
in a separate report when needed. The record format is in
[operations](operations.md#record-evidence).

The CLI validates the record and pins it to the commit and approved run. It
cannot prove that the reviewer was a fresh subagent or inspected the claimed
scope. The supervising session must verify those facts.
