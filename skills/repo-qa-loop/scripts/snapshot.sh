#!/usr/bin/env bash
# v0: literal copy of the SKILL.md snapshot recipe. Usage (in the live repo): snapshot.sh QA_DIR PATH...
QA="$1"; shift; mkdir -p "$QA"
TAG="qa-snapshot-$(date +%F)"
BASE=$(git rev-parse HEAD); T=$(mktemp); rm -f "$T"
GIT_INDEX_FILE="$T" git read-tree "$BASE"
GIT_INDEX_FILE="$T" git add -A -- "$@"
TREE=$(GIT_INDEX_FILE="$T" git write-tree); rm -f "$T"
git tag "$TAG" "$(git commit-tree "$TREE" -p "$BASE" -m 'QA snapshot: files as running')"
echo "$TAG" > "$QA/snapshot-tag"; printf '%s\n' "$@" > "$QA/tool-paths"
