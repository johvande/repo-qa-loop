#!/usr/bin/env bash
# Undo deploy.sh. Keeps every commit made after the deploy; never leaves conflicts in the live folder.
# Usage, from the live repo:  bash rollback.sh QA_DIR
set -eu
die() { echo "rollback: $*" >&2; exit 1; }
[ $# = 1 ] || { echo "usage: rollback.sh QA_DIR" >&2; exit 64; }
QA=$(cd "$1" && pwd) || die "no QA dir: $1"
TOP=$(git rev-parse --show-toplevel) || die "not inside a git work tree"; cd "$TOP"
G="git --no-optional-locks"
[ ! -e "$QA/rolled-back" ] || die "already rolled back ($(cat "$QA/rolled-back")); nothing to do"
[ -s "$QA/deployed-ids" ] || die "no deploy recorded in $QA"
[ ! -e "$(git rev-parse --git-dir)/index.lock" ] || die "another git process holds index.lock; try again when it is done"
PRE=$(cat "$QA/pre-deploy"); DTIP=$(cat "$QA/deployed-tip"); LIVE=$(cat "$QA/live-branch")
[ "$(git symbolic-ref -q --short HEAD)" = "$LIVE" ] || die "live folder is not on $LIVE"
$G diff --cached --quiet || die "the live index has staged changes"
TIP=$(git rev-parse HEAD)
if [ "$TIP" = "$DTIP" ]; then
  git reset -q --keep "$PRE" || die "local edits to deployed files block the rollback; nothing changed"
  echo "$(date '+%F %T') reset to $PRE" > "$QA/rolled-back"; echo "rolled back $LIVE to $PRE"; exit 0
fi
IDS=$(cat "$QA/deployed-ids")
for id in $IDS; do git merge-base --is-ancestor "$id" "$TIP" || die "deployed commit $id is no longer on $LIVE (rewritten by a rebase?); revert the QA commits by hand"; done
mkdir -p "$QA/wt"; WT="$QA/wt/rollback-$(date +%s)"
git worktree add -q --detach "$WT" "$TIP"
if ! out=$(git -C "$WT" revert --no-edit $IDS 2>&1); then
  if [ -n "$(git -C "$WT" ls-files -u)" ]; then why="reverting conflicts with commits made after the deploy"; else why="revert failed: $out"; fi
  git -C "$WT" revert --abort 2>/dev/null || true; git worktree remove --force "$WT"
  die "$why; the live folder is untouched"
fi
NEW=$(git -C "$WT" rev-parse HEAD); git worktree remove --force "$WT"
git -c merge.autoStash=false merge -q --ff-only --no-overwrite-ignore "$NEW" || die "fast-forward refused (local edits in the way?); the live folder is untouched"
echo "$(date '+%F %T') reverted to $NEW" > "$QA/rolled-back"
echo "reverted the deployed commits on $LIVE; later commits kept"
