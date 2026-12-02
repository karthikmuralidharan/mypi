# Sync GitHub and Jira

Use the bundled `scripts/loop` from the project worktree. Read the setup and
resume instructions in [operations](operations.md#set-up-and-resume). Run
`loop where` to check the active run and live state before making changes.

For ticket creation, linking, or mirroring, follow
[link the tickets](operations.md#link-the-tickets). Review the existing
records and obtain the required approvals before writing. If a write is
interrupted, follow the recovery instructions in that section.

For PR status sync, follow [bind the PR](operations.md#bind-the-pr) and
[check the PR](operations.md#check-the-pr). Use `loop sync auto-status`
when the recorded PR state requires a Jira status update.

Do only the requested sync work. Do not bypass the CLI's approval or state
checks. If the requested action or target is unclear, ask the user.
