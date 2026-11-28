#!/usr/bin/env bash
# Save all work in the current worktree (staged, unstaged, untracked) as a patch, when a hook blocks a commit.
# Usage, from the QA worktree:  bash save-patch.sh QA_DIR NAME
set -eu
mkdir -p "$1"; git add -A
git diff-index --cached -p --binary --no-color --no-ext-diff --no-textconv HEAD > "$1/$2.patch"
echo "saved $1/$2.patch"
