#!/usr/bin/env bash
# v0: literal copy of SKILL.md step 5. Usage (in the live repo): deploy.sh QA_DIR QA_BRANCH
QA="$1"; QB="$2"; TAG=$(cat "$QA/snapshot-tag"); P=(); while IFS= read -r l; do P+=("$l"); done < "$QA/tool-paths"
LIVE=$(git symbolic-ref --short HEAD)
if [ "$(git rev-parse HEAD)" != "$(git rev-parse "$TAG^")" ]; then
  git diff --quiet "$TAG" "$LIVE" -- "${P[@]}" || { echo "running code changed: stop"; exit 2; }
  git merge-base --is-ancestor "$LIVE" "$QB" || { echo "rebase first: git rebase --onto $LIVE $TAG $QB"; exit 3; }
else
  git reset -q "$TAG"
fi
git rev-parse HEAD > "$QA/pre-deploy"
git merge -q --ff-only "$QB" || exit 1
git rev-list "$(cat "$QA/pre-deploy")"..HEAD > "$QA/deployed-ids"; git rev-parse HEAD > "$QA/deployed-tip"
