#!/usr/bin/env bash
# Fast-forward the live branch to the QA branch, refusing anything that could lose live work.
# Usage, from the live repo:  bash deploy.sh QA_DIR QA_BRANCH [--check]
#   --check prints the plan (pre-deploy commit, commits, files, rollback) and writes nothing.
# Exit 3: the live branch moved; rebase the QA branch as printed, re-run the suite, run again.
set -eu
die() { echo "deploy: $*" >&2; exit 1; }
QA=$1; QB=$2; MODE=${3:-}
G="git --no-optional-locks"
TAG=$(cat "$QA/snapshot-tag"); P=(); while IFS= read -r l; do [ -n "$l" ] && P+=("$l"); done < "$QA/tool-paths"
LIVE=$(git symbolic-ref -q --short HEAD) || die "live HEAD is detached"
TIP=$(git rev-parse HEAD); SNAP=$(git rev-parse "$TAG^{commit}"); BASE=$(git rev-parse "$TAG^")
$G diff --cached --quiet || die "the live index has staged changes; they would be lost"
[ -z "$(git rev-list --merges "$SNAP..$QB")" ] || die "the QA branch contains merge commits; rebase it linearly"
if [ "$TIP" = "$BASE" ]; then
  PLAN="live branch unmoved: first move $LIVE onto the snapshot (your uncommitted tool files, as a commit)"
  D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
  GIT_INDEX_FILE="$D/i" git read-tree "$SNAP"
  GIT_INDEX_FILE="$D/i" git diff --quiet -- "${P[@]}" || die "running tool files changed since the snapshot; take a new one"
  [ -z "$(GIT_INDEX_FILE="$D/i" git ls-files --others --exclude-standard -- "${P[@]}")" ] || die "new untracked tool files since the snapshot; take a new one"
  PRE=$SNAP
else
  PLAN="live branch moved since the snapshot (other commits are kept)"
  git diff --quiet "$SNAP" "$TIP" -- "${P[@]}" || die "tool files committed on $LIVE since the snapshot differ from it; the running code changed"
  [ -z "$($G status --porcelain -- "${P[@]}")" ] || die "uncommitted tool edits in the live folder"
  PRE=$TIP
fi
git merge-base --is-ancestor "$PRE" "$QB" || { echo "deploy: rebase first, in the QA worktree: git rebase --onto $PRE $TAG $QB  (then re-run the suite)" >&2; exit 3; }
over=""
while IFS= read -r f; do [ -n "$f" ] && { [ -e "$f" ] || [ -L "$f" ]; } && over="$over $f"; done <<EOT
$(git diff --name-only --diff-filter=A "$PRE" "$QB")
EOT
[ -z "$over" ] || die "would overwrite untracked or ignored live files:$over"
echo "plan: $PLAN"
echo "pre-deploy: $PRE"
echo "commits to deploy:"; git log --oneline "$PRE..$QB" | sed 's/^/  /'
echo "files:"; git diff --stat "$PRE" "$QB" | sed 's/^/  /'
echo "rollback: bash $(cd "$(dirname "$0")" && pwd)/rollback.sh $QA"
[ "$MODE" = --check ] && exit 0
if [ "$TIP" = "$BASE" ]; then
  git update-ref -m "qa deploy: snapshot" "refs/heads/$LIVE" "$SNAP" "$TIP" || die "the live branch moved during deploy; nothing changed"
  git reset -q
fi
git merge -q --ff-only --no-overwrite-ignore "$QB" || die "fast-forward refused; live is at $PRE"
echo "$PRE" > "$QA/pre-deploy"; git rev-list "$PRE..HEAD" > "$QA/deployed-ids"
git rev-parse HEAD > "$QA/deployed-tip"; echo "$LIVE" > "$QA/live-branch"
echo "deployed $LIVE to $(git rev-parse --short HEAD)"
