#!/usr/bin/env bash
# bootstrap.sh — restore this pi configuration onto a machine.
#
# Idempotent. Restores CONFIG ONLY — it never writes memory or session data.
# GNU Stow links repo-owned Pi files, extensions, and skills.
#
#   ./bootstrap.sh                # full restore
#   ./bootstrap.sh --config       # config files only, skip `pi install`
#   ./bootstrap.sh --links-only   # only stow repo-owned Pi paths
#   ./bootstrap.sh --adopt        # back up and import conflicting live files
#   ./bootstrap.sh --force        # replace conflicting live paths without backup
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
A="$HOME/.pi/agent"
AGENTS_HOME="$HOME/.agents"
FISH_CONFD="$HOME/.config/fish/conf.d"
FORCE=0
ADOPT=0
CONFIG_ONLY=0
LINKS_ONLY=0
for arg in "$@"; do
  case "$arg" in
  --force) FORCE=1 ;;
  --adopt) ADOPT=1 ;;
  --config) CONFIG_ONLY=1 ;;
  --links-only) LINKS_ONLY=1; CONFIG_ONLY=1 ;;
  *)
    echo "unknown flag: $arg" >&2
    exit 2
    ;;
  esac
done
if [[ $FORCE -eq 1 && $ADOPT -eq 1 ]]; then
  echo "error: --force and --adopt cannot be combined" >&2
  exit 2
fi
STOW_MODE=()
[[ $ADOPT -eq 1 ]] && STOW_MODE+=(--adopt)

need() { command -v "$1" >/dev/null 2>&1 || {
  echo "error: '$1' is required but not installed" >&2
  exit 1
}; }
need pi
need jq
need git
need stow

# Back up live paths before Stow adopts them. Backups must not be discoverable
# as extensions or skills. --force instead removes the conflicting target.
prepare_path() {
  local src="$1" dest="$2" backup="$3" candidate n=1
  [[ -e "$dest" || -L "$dest" ]] || return 0
  [[ -e "$src" && "$dest" -ef "$src" ]] && return 0
  if [[ $FORCE -eq 1 ]]; then
    rm -rf "$dest"
  elif [[ $ADOPT -eq 1 ]]; then
    candidate="$backup"
    while [[ -e "$candidate" || -L "$candidate" ]]; do
      candidate="$backup.$n"
      ((n += 1))
    done
    mkdir -p "$(dirname "$candidate")"
    cp -R "$dest" "$candidate"
    echo "    backed up $dest -> $candidate"
    # An identical directory can be folded into a Stow directory link.
    if [[ -d "$src" && -d "$dest" && ! -L "$dest" ]] && diff -qr "$src" "$dest" >/dev/null 2>&1; then
      rm -rf "$dest"
    fi
  fi
}

# Copy npm and shell files that are maintained outside the repo.
install_file() {
  local src="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [[ -e "$dest" && "$src" -ef "$dest" ]]; then
    echo "    $dest (already linked)"
    return
  fi
  if [[ -e "$dest" && $FORCE -eq 0 && ! -e "$dest.pre-bootstrap" ]]; then
    cp "$dest" "$dest.pre-bootstrap"
    echo "    backed up $(basename "$dest") -> $(basename "$dest").pre-bootstrap"
  fi
  cp "$src" "$dest"
  echo "    $dest"
}

echo "==> config -> $A"
mkdir -p "$A"
CONFIG_STOW=(--no-folding '--ignore=^npm(/|$)' '--ignore=^fish(/|$)' '--ignore=^launchagents(/|$)')
if [[ $ADOPT -eq 1 || $FORCE -eq 1 ]] && ! stow --simulate --dir="$REPO" --target="$A" "${CONFIG_STOW[@]}" config >/dev/null 2>&1; then
  if [[ $ADOPT -eq 1 ]]; then
    stow --simulate --adopt --dir="$REPO" --target="$A" "${CONFIG_STOW[@]}" config
  fi
  for f in settings.json models.json mcp.json AGENTS.md pi-fff.json; do
    prepare_path "$REPO/config/$f" "$A/$f" "$A/$f.pre-bootstrap"
  done
  prepare_path "$REPO/config/extensions/pi-rtk-optimizer/config.json" \
    "$A/extensions/pi-rtk-optimizer/config.json" "$A/extensions/pi-rtk-optimizer/config.json.pre-bootstrap"
fi
stow --dir="$REPO" --target="$A" "${CONFIG_STOW[@]}" "${STOW_MODE[@]+"${STOW_MODE[@]}"}" config

if [[ $LINKS_ONLY -eq 0 ]]; then
echo "==> shell integration"
if command -v fish >/dev/null 2>&1; then
  [[ -f "$REPO/config/fish/pi-fff-mode.fish" ]] &&
    install_file "$REPO/config/fish/pi-fff-mode.fish" "$FISH_CONFD/pi-fff-mode.fish"
  [[ -f "$REPO/config/fish/go-bin-path.fish" ]] &&
    install_file "$REPO/config/fish/go-bin-path.fish" "$FISH_CONFD/go-bin-path.fish"
  [[ -f "$REPO/config/fish/pi-node-ca.fish" ]] &&
    install_file "$REPO/config/fish/pi-node-ca.fish" "$FISH_CONFD/pi-node-ca.fish"
else
  echo "    skip fish conf.d files (fish not installed)"
fi

# Corporate TLS inspection (Cato Networks) breaks Node's CA bundle, so pi's MCP
# client cannot reach mcp.atlassian.com. Export the Cato root the keychain
# already trusts; pi-node-ca.fish points NODE_EXTRA_CA_CERTS at it.
if [[ "$(uname)" == "Darwin" ]]; then
  mkdir -p "$HOME/.config/certs"
  if [[ ! -s "$HOME/.config/certs/cato-root.pem" ]]; then
    security find-certificate -a -c Cato -p /Library/Keychains/System.keychain \
      > "$HOME/.config/certs/cato-root.pem" 2>/dev/null
    [[ -s "$HOME/.config/certs/cato-root.pem" ]] &&
      echo "    exported Cato root -> ~/.config/certs/cato-root.pem" ||
      echo "    no Cato root in keychain (fine when off the corporate network)"
  fi
fi

install_file "$REPO/config/npm/package.json" "$A/npm/package.json"
install_file "$REPO/config/npm/package-lock.json" "$A/npm/package-lock.json"
fi

echo "==> my extensions"
mkdir -p "$A/extensions"
EXT_STOW=(--no-folding '--ignore=(^|/)(node_modules|fixtures)(/|$)' '--ignore=(^|/)(package[^/]*\.json|bun\.lock|tsconfig\.json|smoke\.ts|[^/]*\.test\.ts)$')
shopt -s nullglob
if [[ $ADOPT -eq 1 || $FORCE -eq 1 ]] && ! stow --simulate --dir="$REPO" --target="$A/extensions" "${EXT_STOW[@]}" extensions >/dev/null 2>&1; then
  if [[ $ADOPT -eq 1 ]]; then
    stow --simulate --adopt --dir="$REPO" --target="$A/extensions" "${EXT_STOW[@]}" extensions
  fi
  for f in "$REPO"/extensions/*.ts "$REPO"/extensions/*.js; do
    prepare_path "$f" "$A/extensions/$(basename "$f")" "$A/extensions-pre-bootstrap/$(basename "$f")"
  done
  for d in "$REPO"/extensions/*/; do
    [[ -f "$d/index.ts" ]] || continue
    name="$(basename "$d")"
    prepare_path "$d" "$A/extensions/$name" "$A/extensions-pre-bootstrap/$name"
  done
fi
stow --dir="$REPO" --target="$A/extensions" "${EXT_STOW[@]}" "${STOW_MODE[@]+"${STOW_MODE[@]}"}" extensions
shopt -u nullglob

# Debug adapters for the vendored dap extension. Idempotent; skipped with
# --config since it downloads and builds.
if [[ $CONFIG_ONLY -eq 0 && -x "$REPO/scripts/install-dap-adapters.sh" ]]; then
  echo "==> debug adapters"
  "$REPO/scripts/install-dap-adapters.sh" || echo "    WARN: adapter install reported problems" >&2
fi

echo "==> my skills"
PI_SKILLS=()
SHARED_SKILLS=()
while read -r s; do
  [[ -z "$s" || "$s" == \#* ]] && continue
  group=pi
  if [[ "$s" == shared:* ]]; then s="${s#shared:}"; group=shared; fi
  [[ "$s" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "error: invalid skill name: $s" >&2; exit 1; }
  [[ -d "$REPO/skills/$s" ]] || continue
  if [[ "$group" == shared ]]; then SHARED_SKILLS+=("$s"); else PI_SKILLS+=("$s"); fi
done <"$REPO/manifests/my-skills.txt"

stow_skills() {
  local target="$1"; shift
  local selected=("$@") ignored=('--ignore=(^|/)(__pycache__|\.pytest_cache)(/|$)' '--ignore=(^|/)[^/]*\.py[co]$') dir name item include
  [[ ${#selected[@]} -gt 0 ]] || return 0
  mkdir -p "$target"
  for dir in "$REPO"/skills/*/; do
    [[ -d "$dir" ]] || continue
    name="$(basename "$dir")"
    [[ "$name" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "error: invalid skill directory: $name" >&2; return 1; }
    include=0
    for item in "${selected[@]}"; do [[ "$name" == "$item" ]] && include=1; done
    [[ $include -eq 1 ]] || ignored+=("--ignore=^$name(/|$)")
  done
  if [[ $ADOPT -eq 1 || $FORCE -eq 1 ]] && ! stow --simulate --dir="$REPO" --target="$target" "${ignored[@]+"${ignored[@]}"}" skills >/dev/null 2>&1; then
    if [[ $ADOPT -eq 1 ]]; then
      stow --simulate --adopt --dir="$REPO" --target="$target" "${ignored[@]+"${ignored[@]}"}" skills
    fi
    for item in "${selected[@]}"; do
      prepare_path "$REPO/skills/$item" "$target/$item" "$(dirname "$target")/skills-pre-bootstrap/$item"
    done
  fi
  stow --dir="$REPO" --target="$target" "${ignored[@]+"${ignored[@]}"}" "${STOW_MODE[@]+"${STOW_MODE[@]}"}" skills
}
stow_skills "$A/skills" "${PI_SKILLS[@]+"${PI_SKILLS[@]}"}"
stow_skills "$AGENTS_HOME/skills" "${SHARED_SKILLS[@]+"${SHARED_SKILLS[@]}"}"
for s in "${SHARED_SKILLS[@]+"${SHARED_SKILLS[@]}"}"; do
  legacy="$A/skills/$s"
  if [[ -e "$legacy" || -L "$legacy" ]]; then
    mkdir -p "$A/backups"
    backup="$(mktemp -d "$A/backups/shared-skill.XXXXXXXX")"
    mv "$legacy" "$backup/"
    echo "    backed up the old Pi copy to $backup/$s"
  fi
done

if [[ $CONFIG_ONLY -eq 1 ]]; then
  echo
  if [[ $LINKS_ONLY -eq 1 ]]; then
    echo "Repo-owned Pi paths stowed. Other setup was skipped."
  else
    echo "Config restored (--config). Skipped package installs."
  fi
  exit 0
fi

echo "==> pi packages"
# Use the source from each package entry. Pi keeps the resource filters from settings.json.
jq -r '.packages[]? | if type == "object" then .source else . end' "$REPO/config/settings.json" | while read -r p; do
  [[ -z "$p" ]] && continue
  echo "    pi install $p"
  pi install "$p" || echo "    WARN: failed to install $p — continuing" >&2
done

echo "==> mnemosyne CLI (runtime dep of @mnemosyne-oss/pi-mnemosyne)"
# The extension proxies every mnemosyne_* tool call to the `mnemosyne` binary
# via spawn; without it the tools install fine but error at call time. uv tool
# install keeps it isolated and puts the binary on PATH at ~/.local/bin.
if command -v mnemosyne >/dev/null 2>&1; then
  echo "    mnemosyne already on PATH ($(command -v mnemosyne)) — skipping"
elif command -v uv >/dev/null 2>&1; then
  uv tool install mnemosyne-memory ||
    echo "    WARN: uv tool install failed — install mnemosyne-memory by hand" >&2
else
  echo "    WARN: uv not found — install uv, then: uv tool install mnemosyne-memory" >&2
fi

echo "==> third-party skills (~/.agents/skills)"
LOCK="$REPO/manifests/agents-skill-lock.json"
if [[ -f "$LOCK" ]]; then
  mkdir -p "$AGENTS_HOME/skills"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  jq -r '.skills | to_entries[] | "\(.key)\t\(.value.sourceUrl)\t\(.value.skillPath)"' "$LOCK" |
    while IFS=$'\t' read -r name url skillpath; do
      if [[ -d "$AGENTS_HOME/skills/$name" ]]; then
        echo "    $name already present, skipping"
        continue
      fi
      echo "    cloning $name from $url"
      if git clone --depth 1 --quiet "$url" "$tmp/$name" 2>/dev/null; then
        # skillPath points at the SKILL.md; we want its containing folder
        srcdir="$tmp/$name/$(dirname "$skillpath")"
        [[ -f "$tmp/$name/$skillpath" ]] && cp -R "$srcdir" "$AGENTS_HOME/skills/$name" ||
          echo "    WARN: $skillpath not found in $name" >&2
      else
        echo "    WARN: clone failed for $name" >&2
      fi
    done
  install_file "$LOCK" "$AGENTS_HOME/.skill-lock.json"
fi

cat <<'EOF'

────────────────────────────────────────────────────────────────
Restore complete. Manual steps that cannot be automated:

  1. Auth       — run `pi` and sign in for any non-Aperture provider (e.g.
                  ChatGPT Plus/Pro OAuth for Codex models); credentials live
                  in ~/.pi/agent/auth.json (never versioned).
  2. Tailnet    — all model routing comes from ~/.pi/agent/models.json,
                  which points at the Aperture gateway; the tailnet must be
                  joined (or bridge mode) for it to resolve.
  3. Trust      — pi re-prompts per directory on first use;
                  ~/.pi/agent/trust.json is machine-specific.
  4. Memory     — data intentionally NOT restored. The
                  mnemosyne CLI itself was installed above when uv was present;
                  if it warned, run: uv tool install mnemosyne-memory
  5. Natives    — if a tool errors with NODE_MODULE_VERSION,
                  see skills/rebuild-pi-native-modules/.

Verify with:  pi --version
────────────────────────────────────────────────────────────────
EOF
