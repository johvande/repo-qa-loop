#!/usr/bin/env bash
# Undo deploy.sh. Keeps every commit made after the deploy; never leaves conflicts in the live folder.
# Usage, from the live repo:  bash rollback.sh QA_DIR
set -eu
die() { echo "rollback: $*" >&2; exit 1; }
QA=$1; G="git --no-optional-locks"
PRE=$(cat "$QA/pre-deploy"); DTIP=$(cat "$QA/deployed-tip"); LIVE=$(cat "$QA/live-branch")
[ "$(git symbolic-ref -q --short HEAD)" = "$LIVE" ] || die "live folder is not on $LIVE"
$G diff --cached --quiet || die "the live index has staged changes"
TIP=$(git rev-parse HEAD)
if [ "$TIP" = "$DTIP" ]; then
  git reset -q --keep "$PRE" || die "local edits to deployed files block the rollback; nothing changed"
  echo "rolled back $LIVE to $PRE"; exit 0
fi
IDS=$(cat "$QA/deployed-ids")
for id in $IDS; do git merge-base --is-ancestor "$id" "$TIP" || die "deployed commit $id is no longer on $LIVE (rewritten by a rebase?); revert the QA commits by hand"; done
WT="$QA/wt/rollback-$(date +%s)"; mkdir -p "$QA/wt"
git worktree add -q --detach "$WT" "$TIP"
if ! git -C "$WT" revert --no-edit $IDS >/dev/null 2>&1; then
  git -C "$WT" revert --abort 2>/dev/null || true; git worktree remove --force "$WT"
  die "reverting conflicts with commits made after the deploy; the live folder is untouched"
fi
NEW=$(git -C "$WT" rev-parse HEAD); git worktree remove --force "$WT"
git merge -q --ff-only --no-overwrite-ignore "$NEW" || die "fast-forward refused; nothing changed"
echo "reverted the deployed commits on $LIVE; later commits kept"
