#!/usr/bin/env bash
# Tag the live tool exactly as it is running, without touching the live branch, index or files.
# Usage, from the live repo:  bash snapshot.sh QA_DIR TOOL_PATH...
#   TOOL_PATH: the files and directories the tool consists of (code, config templates), not data,
#   secrets or user content. Writes QA_DIR/snapshot-tag, tool-paths and snapshot-kind for deploy.sh.
#   Set QA_ALLOW_IGNORED=1 only after checking that the ignored files it lists aren't needed to run.
set -eu
die() { echo "snapshot: $*" >&2; exit 1; }
[ $# -ge 2 ] || { echo "usage: snapshot.sh QA_DIR TOOL_PATH..." >&2; exit 64; }
QA=$(mkdir -p "$1" && cd "$1" && pwd); shift
G="git --no-optional-locks"
for p in "$@"; do [ -e "$p" ] || die "no such path in the live tree: $p"; done
PFX=$(git rev-parse --show-prefix) || die "not inside a git work tree"
A=(); for p in "$@"; do A+=("$PFX${p%/}"); done; set -- "${A[@]}"
cd "$(git rev-parse --show-toplevel)"
lv=$($G ls-files -v -- "$@") || die "cannot list tool files"; hidden=$(printf '%s\n' "$lv" | grep -E '^[a-zS] ' || true)
[ -z "$hidden" ] || die "files marked skip-worktree/assume-unchanged hide local edits: $hidden"
[ -z "$($G ls-files -s -- "$@" | awk '$1==160000')" ] || die "submodule inside tool paths: its working state can't be captured"
nested=$(find "$@" -mindepth 1 -name .git | head -1) || die "cannot scan tool paths"
[ -z "$nested" ] || die "nested git repo inside tool paths: ${nested%/.git}"
ign=$($G ls-files --others --ignored --exclude-standard -- "$@") || die "cannot list ignored files"
if [ -n "$ign" ] && [ "${QA_ALLOW_IGNORED:-}" != 1 ]; then
  die "ignored files inside tool paths would be left out of the snapshot:
$ign
If none of them is needed to run the tool, re-run with QA_ALLOW_IGNORED=1."
fi
BASE=$(git rev-parse --verify 'HEAD^{commit}')
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export GIT_INDEX_FILE="$D/index"
git read-tree "$BASE"
git add -A -- "$@"
git diff --quiet -- "$@" || die "tool files changed while snapshotting; try again"
[ -z "$(git ls-files --others --exclude-standard -- "$@")" ] || die "untracked tool files were not captured"
TREE=$(git write-tree)
unset GIT_INDEX_FILE
TAG="qa-snapshot-$(date +%Y%m%d-%H%M%S)"; n=1
while git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; do n=$((n+1)); TAG="${TAG%-r*}-r$n"; done
if [ "$TREE" = "$(git rev-parse "$BASE^{tree}")" ]; then
  KIND=head; git tag "$TAG" "$BASE"          # nothing uncommitted in the tool paths: tag HEAD itself
else
  KIND=captured; git tag "$TAG" "$(git commit-tree "$TREE" -p "$BASE" -m 'QA snapshot: files as running')"
fi
echo "$TAG" > "$QA/snapshot-tag"; printf '%s\n' "$@" > "$QA/tool-paths"; echo "$KIND" > "$QA/snapshot-kind"
echo "snapshot $TAG (parent $BASE). Uncommitted tool files captured:"
git diff --name-status "$BASE" "$TAG" | sed 's/^/  /'
