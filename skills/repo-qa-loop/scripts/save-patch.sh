#!/usr/bin/env bash
# v0: literal copy of the SKILL.md hook-patch line. Usage (in the QA worktree): save-patch.sh QA_DIR NAME
git add -A && git diff --cached --binary > "$1/$2.patch"
