# Maintain the loop tooling

MyPi keeps the source in `skills/loop`. The installed skill and CLI live in
`~/.agents/skills/loop`.

- Read `SKILL.md` and [operations](operations.md) in the copy you edit.
- Read `scripts/loop` for the current commands and approval checks.
- Reuse the GitHub and Jira helpers in `scripts/lib/common.sh`.
- Before changing a write command, check how it recovers when a request
  succeeds but the response is lost.
- Test changes with the mocked suite. From the `loop` directory, run
  `python3 tests/test_loop.py` with Bash 4 or later on `PATH`.
