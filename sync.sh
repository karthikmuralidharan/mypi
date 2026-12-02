#!/usr/bin/env bash
# sync.sh — pull the live pi configuration into this repo.
#
# Copies CONFIG ONLY. Never touches memory, sessions, or any database.
# Safe to run repeatedly; review `git diff` afterwards before committing.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
A="$HOME/.pi/agent"
AGENTS_HOME="$HOME/.agents"
FISH_CONFD="$HOME/.config/fish/conf.d"

[[ -d "$A" ]] || {
  echo "error: $A not found — is pi installed?" >&2
  exit 1
}

capture_file() {
  local src="$1" dest="$2"
  if [[ -e "$dest" && "$src" -ef "$dest" ]]; then
    echo "    $dest (already linked)"
    return
  fi
  mkdir -p "$(dirname "$dest")"
  cp "$src" "$dest"
  echo "    $dest"
}

contains_repo_links() {
  local src="$1" repo_dir="$2" link target
  while IFS= read -r -d '' link; do
    target="$(realpath "$link" 2>/dev/null)" || continue
    case "$target" in "$repo_dir/"*) return 0 ;; esac
  done < <(find "$src" -type l -print0)
  return 1
}

echo "==> config"
for f in settings.json models.json mcp.json AGENTS.md pi-fff.json; do
  if [[ -f "$A/$f" ]]; then
    capture_file "$A/$f" "$REPO/config/$f"
  else
    echo "    skip $f (not present)"
  fi
done

echo "==> shell integration"
mkdir -p "$REPO/config/fish"
if [[ -f "$FISH_CONFD/pi-fff-mode.fish" ]]; then
  capture_file "$FISH_CONFD/pi-fff-mode.fish" "$REPO/config/fish/pi-fff-mode.fish"
else
  echo "    skip pi-fff-mode.fish (not present)"
fi

echo "==> npm manifests"
mkdir -p "$REPO/config/npm"
capture_file "$A/npm/package.json" "$REPO/config/npm/package.json"
capture_file "$A/npm/package-lock.json" "$REPO/config/npm/package-lock.json"

# The Aperture gateway publishes its own catalogue, so models.json can drift
# behind it silently. Report that here rather than discovering it months later;
# --check never writes, so a sync stays a capture-only operation.
echo "==> aperture catalogue drift"
if "$REPO/scripts/sync-aperture-models.py" --check >/tmp/aperture-drift.$$ 2>&1; then
  echo "    models.json matches the gateway"
else
  rc=$?
  if [[ $rc -eq 1 ]]; then
    echo "    DRIFT — the gateway serves models that models.json does not list:"
    sed -n '/=== added ===/,/=== field changes/p' /tmp/aperture-drift.$$ |
      grep -E '^  [a-z]' | sed 's/^/    /'
    echo "    run: scripts/sync-aperture-models.py   (then review git diff)"
  else
    echo "    skipped (gateway unreachable — is the tailnet up?)"
  fi
fi
rm -f /tmp/aperture-drift.$$

echo "==> extension config"
mkdir -p "$REPO/config/extensions/pi-rtk-optimizer"
[[ -f "$A/extensions/pi-rtk-optimizer/config.json" ]] &&
  capture_file "$A/extensions/pi-rtk-optimizer/config.json" "$REPO/config/extensions/pi-rtk-optimizer/config.json"

echo "==> my extensions"
# Anything in ~/.pi/agent/extensions/ that is NOT tool-managed and NOT a
# config file for an installed plugin. herdr's file is .gitignore'd.
mkdir -p "$REPO/extensions"
find "$A/extensions" -maxdepth 1 \( -type f -o -type l \) \( -name '*.ts' -o -name '*.js' \) -print0 |
  while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    if head -3 "$f" | grep -qiE 'installed by|managed by'; then
      echo "    skip $base (tool-managed)"
    else
      capture_file "$f" "$REPO/extensions/$base"
    fi
  done

# Directory extensions are repo-owned. Bootstrap links them into live Pi,
# so edits through either path already change the repo.
shopt -s nullglob
for f in "$REPO"/extensions/*/index.ts; do
  name="$(basename "$(dirname "$f")")"
  # Skip if already installed to live (bootstrap handles the install).
  [[ -f "$A/extensions/$name/index.ts" ]] && continue
  echo "    (extensions/$name not yet installed to live — bootstrap will do it)"
done
shopt -u nullglob

echo "==> my skills (allowlist: manifests/my-skills.txt)"
while read -r s; do
  [[ -z "$s" || "$s" == \#* ]] && continue
  skills_dir="$A/skills"
  if [[ "$s" == shared:* ]]; then
    s="${s#shared:}"
    skills_dir="$AGENTS_HOME/skills"
  fi
  [[ -n "$s" ]] || continue
  if [[ -d "$skills_dir/$s" ]]; then
    src="$skills_dir/$s"
    dest="$REPO/skills/$s"
    if [[ -e "$dest" && "$src" -ef "$dest" ]]; then
      echo "    skills/$s (already linked)"
      continue
    fi
    # Never replace a repo skill from an unexpected link or from its own subtree.
    if [[ -L "$src" ]]; then
      echo "    WARN: skip $s (unexpected skill symlink)" >&2
      continue
    fi
    if [[ -d "$dest" ]]; then
      src_real="$(cd "$src" && pwd -P)"
      dest_real="$(cd "$dest" && pwd -P)"
      case "$src_real/" in
        "$dest_real/"*) echo "    WARN: skip $s (source is inside repo skill)" >&2; continue ;;
      esac
      if contains_repo_links "$src" "$dest_real"; then
        echo "    WARN: skip $s (contains repo links; capture new files manually)" >&2
        continue
      fi
    fi
    rm -rf "$dest"
    cp -R "$src" "$dest"
    echo "    skills/$s"
  else
    echo "    WARN: $s listed in manifest but missing from $skills_dir/" >&2
  fi
done <"$REPO/manifests/my-skills.txt"

echo "==> third-party skill manifest"
[[ -f "$AGENTS_HOME/.skill-lock.json" ]] &&
  capture_file "$AGENTS_HOME/.skill-lock.json" "$REPO/manifests/agents-skill-lock.json"

echo
echo "Done. Review before committing:"
echo "    git -C \"$REPO\" status --short"
echo "    git -C \"$REPO\" diff"
