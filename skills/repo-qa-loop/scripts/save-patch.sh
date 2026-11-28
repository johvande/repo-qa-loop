#!/usr/bin/env bash
# Save all work in the QA worktree (staged, unstaged, untracked) as a patch, without touching its index.
# Use when a hook blocks a commit. Usage, from the QA worktree:  bash save-patch.sh QA_DIR NAME
set -eu
die() { echo "save-patch: $*" >&2; exit 1; }
[ $# = 2 ] || { echo "usage: save-patch.sh QA_DIR NAME" >&2; exit 64; }
GD=$(cd "$(git rev-parse --git-dir)" && pwd -P) || die "not inside a git work tree"
CD=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)
[ "$GD" != "$CD" ] || die "run this in the QA worktree, not the live repo"
mkdir -p "$1"; F="$1/$2.patch"; [ ! -e "$F" ] || die "$F already exists; pick another name"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cd "$(git rev-parse --show-toplevel)"
export GIT_INDEX_FILE="$T/i"; git read-tree HEAD; git add -A
git diff-index --cached -p --binary --no-color --no-ext-diff --no-textconv HEAD > "$T/p"; unset GIT_INDEX_FILE
mv "$T/p" "$F"; echo "saved $F"
ign=$(git ls-files --others --ignored --exclude-standard) || true
[ -z "$ign" ] || { echo "left out (ignored):"; printf '%s\n' "$ign" | sed 's/^/  /'; }
