#!/usr/bin/env bash
# Fast-forward the live branch to the QA branch. Every check runs before the first write; a refusal
# leaves the live branch, index and files exactly as they were.
# Usage, from the live repo:  bash deploy.sh QA_DIR QA_BRANCH [--check]
#   --check prints the plan (pre-deploy commit, commits, files, rollback) and writes nothing.
# Exit 3: the live branch moved; rebase the QA branch as printed, re-run the suite, run again.
set -eu
die() { echo "deploy: $*" >&2; exit 1; }
{ [ $# -ge 2 ] && [ $# -le 3 ]; } || { echo "usage: deploy.sh QA_DIR QA_BRANCH [--check]" >&2; exit 64; }
case ${3-} in ""|--check) ;; *) die "unknown option: $3" ;; esac
QA=$(cd "$1" && pwd) || die "no QA dir: $1"; QB=$2; MODE=${3-}
TOP=$(git rev-parse --show-toplevel) || die "not inside a git work tree"; cd "$TOP"
G="git --no-optional-locks"
[ ! -e "$(git rev-parse --git-dir)/index.lock" ] || die "another git process holds index.lock; try again when it is done"
TAG=$(cat "$QA/snapshot-tag"); P=(); while IFS= read -r l; do [ -n "$l" ] && P+=("$l"); done < "$QA/tool-paths"
[ ${#P[@]} -gt 0 ] || die "no tool paths recorded in $QA/tool-paths"
QBSHA=$(git rev-parse -q --verify "$QB^{commit}") || die "no such QA branch: $QB"
LIVE=$(git symbolic-ref -q --short HEAD) || die "live HEAD is detached"
TIP=$(git rev-parse HEAD); SNAP=$(git rev-parse "$TAG^{commit}")
KIND=$(cat "$QA/snapshot-kind" 2>/dev/null || echo captured)
if [ "$KIND" = head ]; then BASE=none; else BASE=$(git rev-parse "$TAG^"); fi   # head: nothing to commit first
$G diff --cached --quiet || die "the live index has staged changes; they would be lost"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
if [ "$TIP" = "$BASE" ]; then
  PLAN="live branch unmoved: first move $LIVE onto the snapshot, which commits these uncommitted live files:"
  GIT_INDEX_FILE="$T/s" git read-tree "$SNAP"
  GIT_INDEX_FILE="$T/s" git diff --quiet -- "${P[@]}" || die "running tool files changed since the snapshot; take a new one"
  x=$(GIT_INDEX_FILE="$T/s" git ls-files --others --exclude-standard -- "${P[@]}") || die "cannot list tool files"
  [ -z "$x" ] || die "new untracked tool files since the snapshot; take a new one"
  PRE=$SNAP
else
  if [ "$TIP" = "$SNAP" ]; then PLAN="live branch unchanged since the snapshot"; else PLAN="live branch moved since the snapshot (other commits are kept)"; fi
  git diff --quiet "$SNAP" "$TIP" -- "${P[@]}" || die "tool files committed on $LIVE since the snapshot differ from it; the running code changed"
  x=$($G status --porcelain -- "${P[@]}") || die "cannot read live status"
  [ -z "$x" ] || die "uncommitted tool edits in the live folder"
  PRE=$TIP
fi
rc=0; git merge-base --is-ancestor "$PRE" "$QBSHA" || rc=$?
if [ $rc = 1 ]; then echo "deploy: rebase first, in the QA worktree: git rebase --onto $PRE $TAG $QB  (then re-run the suite)" >&2; exit 3; fi
[ $rc = 0 ] || die "cannot compare $PRE with $QB"
N=$(git rev-list --count "$PRE..$QBSHA"); [ "$N" -gt 0 ] || die "nothing to deploy: $QB has no commits after $PRE"
x=$(git rev-list --merges "$PRE..$QBSHA") || die "cannot list QA commits"; [ -z "$x" ] || die "the QA commits include merges; rebase them linearly"
# Dry-run the whole fast-forward against the working tree: local edits or untracked files in the way.
GIT_INDEX_FILE="$T/d" git read-tree "$PRE"; GIT_INDEX_FILE="$T/d" git update-index -q --refresh >/dev/null || true
GIT_INDEX_FILE="$T/d" git read-tree -m -u -n "$PRE" "$QBSHA" >"$T/err" 2>&1 || die "the fast-forward would overwrite live work: $(head -3 "$T/err")"
# read-tree overwrites ignored files: refuse any path the QA commits create that already exists.
git diff -z --no-renames --name-only --diff-filter=A "$PRE" "$QBSHA" > "$T/added"
while IFS= read -r -d '' f; do { [ -e "$f" ] || [ -L "$f" ]; } && die "would overwrite an untracked or ignored live file: $f"; done < "$T/added"
echo "plan: $PLAN"; [ "$TIP" = "$BASE" ] && git diff --name-status "$BASE" "$SNAP" | sed 's/^/  /'
echo "pre-deploy: $PRE"
echo "commits to deploy:"; git log --oneline "$PRE..$QBSHA" | sed 's/^/  /'
echo "files:"; git diff --stat "$PRE" "$QBSHA" | sed 's/^/  /'
echo "rollback: bash $(cd "$(dirname "$0")" && pwd)/rollback.sh $QA"
[ "$MODE" = --check ] && exit 0
clear_state() { rm -f "$QA/pre-deploy" "$QA/deployed-ids" "$QA/deployed-tip" "$QA/live-branch"; }
undo() { # put the live branch and index back on TIP; loud if that fails
  git update-ref -m "qa deploy: undo" "refs/heads/$LIVE" "$TIP" "$SNAP" && git reset -q "$TIP" \
    && [ "$(git rev-parse HEAD)" = "$TIP" ] && { clear_state; return 0; }
  echo "deploy: $LIVE was NOT restored. It is at $(git rev-parse HEAD); restore it with:" >&2
  echo "  git -C $TOP update-ref refs/heads/$LIVE $TIP && git -C $TOP reset -q $TIP" >&2
  return 1
}
echo "$PRE" > "$QA/pre-deploy"; git rev-list "$PRE..$QBSHA" > "$QA/deployed-ids"
echo "$QBSHA" > "$QA/deployed-tip"; echo "$LIVE" > "$QA/live-branch"; rm -f "$QA/rolled-back"
if [ "$TIP" = "$BASE" ]; then
  git update-ref -m "qa deploy: snapshot" "refs/heads/$LIVE" "$SNAP" "$TIP" || { clear_state; die "the live branch moved during deploy; nothing changed"; }
  git reset -q || { undo || exit 1; die "could not update the live index; restored $LIVE to $TIP"; }
fi
if ! git -c merge.autoStash=false merge -q --ff-only --no-overwrite-ignore "$QBSHA"; then
  if [ "$TIP" = "$BASE" ]; then undo || exit 1; else clear_state; fi
  die "fast-forward refused; $LIVE is at $TIP as before"
fi
x=$($G status --porcelain) || true; ! printf '%s\n' "$x" | grep -q '^U' || die "UNMERGED FILES IN THE LIVE FOLDER after deploy; run rollback.sh now"
echo "deployed $LIVE to $(git rev-parse --short HEAD)"
