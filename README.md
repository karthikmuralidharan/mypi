# mypi

My [pi](https://github.com/earendil-works/pi) configuration, version controlled
so a machine can be rebuilt from scratch.

Tracks **configuration and work I authored**. Does not track **data** — memory,
sessions, and caches stay local. See the commit history for
exactly where that line sits and why.

## Layout

```text
config/                     declarative pi setup
  settings.json               thinking level, packages[], default model
  models.json                 Aperture gateway providers — see "Model routing"
  mcp.json                    MCP server registrations
  AGENTS.md                   global agent instructions
  npm/package{,-lock}.json    exact pins for all 26 pi extensions
  extensions/                 config for installed extensions
extensions/                 pi extensions I write myself
  shadow-review/              local, advisory code reviewer
skills/                     the 7 skills I authored
manifests/
  my-skills.txt               allowlist: my skills vs plugin skills
  agents-skill-lock.json      provenance for third-party ~/.agents/skills
docs/OMP-PORT-PLAN.md       researched oh-my-pi features worth porting
bootstrap.sh                repo  -> machine  (restore)
sync.sh                     machine -> repo   (capture)
```

## Restore onto a fresh machine

```bash
brew install pi-coding-agent jq stow   # prerequisites
git clone git@github.com:karthikmuralidharan/mypi.git
cd mypi && ./bootstrap.sh
```

`bootstrap.sh` uses GNU Stow to link repo-owned configuration, extensions, and
authored skills into Pi. It puts `loop` in `~/.agents/skills/` and the other
authored skills in `~/.pi/agent/skills/`. Extension runtime files are linked
individually to exclude development files. Pi's npm manifests and shell files
are copied. Credentials, sessions, caches, and installed packages stay local.

Stow refuses conflicts by default. To preserve existing live files, run
`./bootstrap.sh --adopt`. This backs them up, then imports their contents into
the repo. Review the repo diff before committing. Extension and skill backups
stay outside the directories Pi scans.

Flags: `--config` skips package installs; `--links-only` only stows Pi paths;
`--force` replaces conflicts without backups. Do not combine `--force` and
`--adopt`. Moving the repo breaks existing links. Inspect conflicts before you
replace them. Run `/reload` in Pi after changing the links.

Three things it cannot do for you, and it says so on exit: sign in, re-trust
directories, and restore memory.

## Model routing

All models route through the Aperture gateway, declared in
`config/models.json` — pi's native custom-provider file, no extension or
launcher involved. Three providers cover the gateway's protocol shapes:
`aperture-bedrock` (Claude, Bedrock Converse — the gateway serves Claude
only through its bedrock endpoints, not Anthropic Messages),
`aperture-responses` (OpenAI, Responses API), and `aperture-completions`
(OpenAI, chat completions). The gateway sits on the tailnet and needs no
credential, so `apiKey` is a placeholder and `AWS_BEDROCK_SKIP_AUTH=1`
(set in `config/fish/config.fish`) lets the bedrock client skip request
signing. `web_research` (`extensions/websearch`) resolves a model from the
same file through pi's model registry, so the gateway host lives in
exactly one place.

See `docs/CHANGELOG.md` for the retired approaches: the always-on
`@aliou/pi-ts-aperture` extension, the `aperture` launcher binary, and the
bedrock endpoint-override env var.

## Browser automation

Use the bundled `agent-browser` skill for browser work and recordings. The
Chrome CDP package is not installed by this setup. The old Drive-specific CDP
skill is retained in the repo, but it is not installed or enabled.

## Local code review

The Karpathy guidance lives in `config/AGENTS.md`. The original Karpathy
extension is disabled. `shadow-review` provides local, non-blocking feedback
for source-code writes and edits. Toggle it with `/shadow-review`.

The default review endpoint is oMLX at `http://127.0.0.1:8000/v1`, using
`Inkling-2-Mini-oQ4e-mtp`. Set `shadowReview` in `config/settings.json` to use
another local OpenAI-compatible endpoint and model. Model weights and the oMLX
server are not included in this repo. See `extensions/shadow-review/README.md`
for configuration and test details.

## Capture changes back

After changing anything through pi's UI (adding a package, switching models,
editing a skill):

```bash
./sync.sh
git diff          # review — sync.sh only reads config, never data
git commit -am "add pi-lens, bump default model"
```

Linked files change the repo directly. `sync.sh` skips links to the same repo
files. For a partially stowed skill, it skips the directory to protect repo
changes. Copy any new live-only files into the repo yourself. Directory
extensions, including `shadow-review`, are maintained in the repo.

## What is deliberately absent

- **Memory.** Durable cross-session memory lives in mnemosyne's SQLite store
  (`~/.hermes/mnemosyne/data/mnemosyne.db`) — irreplaceable but data, not
  config: different lifecycle, changes every session, contains work context.
  Excluded for now; see the commit history for how to add it later if that
  call changes.
- **Plugin content.** MyPi records package sources in `settings.json`.
  Pi installs their files when you restore the configuration.
- **Secrets.** `auth.json` is gitignored and was never copied in. Verified with
  a pattern scan before the first commit.
