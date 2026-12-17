#!/usr/bin/env bash
# Symlink every skill in this repo into ~/.claude/skills (Claude Code) and
# ~/.agents/skills (Codex, Gemini CLI, ...), one symlink per skill.
# Idempotent: correct links are left alone, stale links are re-pointed,
# real files/dirs are never clobbered (warned and skipped). Links into this repo
# that no longer match a skill are pruned; links to anywhere else are not touched.
#
#   sync.sh [--dry-run]    # --dry-run prints the same actions and changes nothing
#
# .sync-skip (optional, repo root) names skills to leave out, one per line; # comments.

# `sh sync.sh` ignores the shebang, so switch to Bash before using its syntax.
if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi
# macOS /bin/sh is Bash running in POSIX mode, which disables process substitution.
set +o posix
set -euo pipefail

DRY_RUN=""
case "$#:${1:-}" in
  0:) ;;
  1:--dry-run) DRY_RUN=1 ;;
  *) echo "usage: sync.sh [--dry-run]" >&2; exit 2 ;;
esac

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_REAL="$(cd "$REPO_DIR" && pwd -P)"
TARGETS=("$HOME/.claude/skills" "$HOME/.agents/skills")

run() { [[ -n "$DRY_RUN" ]] || "$@"; }

has_line() { # $1=newline-separated list, $2=line
  [[ $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]
}

# Every dir holding a SKILL.md, relative to the repo: top-level skills (<name>) and
# plugin-bundled skills (<plugin>/skills/<name>). Hidden folders hold scratch work.
skill_dirs() {
  (cd "$REPO_DIR" && find . -mindepth 2 -maxdepth 4 -name SKILL.md \
    -not -path "*/node_modules/*" -not -path "*/.*/*") \
    | sed -e 's|^\./||' -e 's|/SKILL\.md$||' | sort -u
}

skip_names() {
  [[ ! -f "$REPO_DIR/.sync-skip" ]] ||
    sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$REPO_DIR/.sync-skip"
}

link() { # $1=skill dir, $2=target parent
  local src="$1" name dest was
  name="$(basename "$1")"
  dest="$2/$name"
  if [[ -L "$dest" ]]; then
    was="$(readlink "$dest")"
    if [[ "$was" == "$src" ]]; then
      echo "  ok      $dest"
    else
      run ln -sfn "$src" "$dest"
      echo "  updated $dest -> $src (was $was)"
    fi
  elif [[ -e "$dest" ]]; then
    echo "  SKIP    $dest exists and is not a symlink — resolve by hand" >&2
  else
    run ln -s "$src" "$dest"
    echo "  linked  $dest -> $src"
  fi
}

# Where a link points, with the folders above the last name resolved. Works on dead
# links too: it resolves from the nearest folder that still exists.
link_target() {
  local to rest dir
  to="$(readlink "$1")"
  [[ "$to" == /* ]] || to="$(dirname "$1")/$to"
  rest="/$(basename "$to")"
  dir="$(dirname "$to")"
  while [[ ! -d "$dir" ]]; do
    rest="/$(basename "$dir")$rest"
    dir="$(dirname "$dir")"
  done
  echo "$(cd "$dir" && pwd -P)$rest"
}

prune() { # $1=target parent
  local dest to was
  for dest in "$1"/*; do
    # A name being linked was settled by link().
    if [[ ! -L "$dest" ]] || has_line "$NAMES" "$(basename "$dest")"; then continue; fi
    to="$(link_target "$dest")"
    if [[ "$to" == "$REPO_REAL"/* ]] && ! has_line "$DIRS" "${to#"$REPO_REAL"/}"; then
      was="$(readlink "$dest")"
      run rm "$dest"
      echo "  pruned  $dest (was $was)"
    fi
  done
}

SKIP="$(skip_names)"
DIRS=""   # repo-relative skill dirs to link
NAMES=""  # and their names
while IFS= read -r dir; do
  [[ -n "$dir" ]] || continue
  name="$(basename "$dir")"
  if has_line "$SKIP" "$name"; then
    echo "skipped $name (.sync-skip)"
    continue
  fi
  DIRS="$DIRS$dir"$'\n'
  NAMES="$NAMES$name"$'\n'
done < <(skill_dirs)

for target in "${TARGETS[@]}"; do
  run mkdir -p "$target"
  echo "$target"
  while IFS= read -r dir; do
    [[ -z "$dir" ]] || link "$REPO_DIR/$dir" "$target"
  done <<< "$DIRS"
  prune "$target"
done
[[ -z "$DRY_RUN" ]] || echo "Dry run: nothing changed."
