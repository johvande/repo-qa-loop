#!/usr/bin/env bash
# Executes the git recipes in skills/repo-qa-loop/SKILL.md in throwaway repos and checks
# the invariants the skill claims. Usage: bash tests/bench/recipes.sh [RESULTS_JSON]
# Needs only git and a POSIX shell (macOS bash 3.2 compatible). No network.
set -u
OUT="${1:-}"
ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
PASS=0; FAIL=0; RESULTS=""

check() { # check NAME WHY cmd...
  local name="$1" why="$2"; shift 2
  if ( "$@" ) >"$ROOT/$name.log" 2>&1; then PASS=$((PASS+1)); echo "ok   $name"; r=pass
  else FAIL=$((FAIL+1)); echo "FAIL $name: $why"; sed 's/^/     /' "$ROOT/$name.log" | tail -8; r=fail; fi
  RESULTS="$RESULTS{\"case\":\"$name\",\"result\":\"$r\"},"
}

g() { git -c user.email=t@t -c user.name=t "$@"; }

# A "live" repo: committed tool + note, then uncommitted edits as the tool actually runs.
mklive() {
  local d="$ROOT/$1"; mkdir -p "$d"; cd "$d" || exit 1
  g init -q -b main .
  echo v1 > tool.sh; echo n1 > note.md; mkdir -p "my dir"; echo s1 > "my dir/sub tool.sh"
  g add . && g commit -qm init
  echo v2 > tool.sh; echo h1 > helper.sh; echo s2 > "my dir/sub tool.sh"   # running code, uncommitted
  echo KEY=x > secrets.env; echo data > inbox.db                            # must stay out
}

# The snapshot recipe from SKILL.md step 0, with the chosen paths as arguments.
snapshot() {
  BASE=$(git rev-parse HEAD); T=$(mktemp); rm -f "$T"
  GIT_INDEX_FILE="$T" git read-tree "$BASE"
  GIT_INDEX_FILE="$T" git add -A -- "$@"
  TREE=$(GIT_INDEX_FILE="$T" git write-tree); rm -f "$T"
  g tag qa-snapshot "$(g commit-tree "$TREE" -p "$BASE" -m 'QA snapshot: files as running')"
}

qa_commit() { # make one QA commit on qa branch in a worktree outside the live folder
  [ -d "$ROOT/wt-$1" ] || git worktree add -q "$ROOT/wt-$1" -b qa qa-snapshot
  echo "$2" > "$ROOT/wt-$1/tool.sh"; g -C "$ROOT/wt-$1" commit -qam "qa: $2"
}

case_snapshot_leaves_live_untouched() {
  mklive s1; git status --porcelain >/dev/null; cp .git/index "$ROOT/s1.idx"
  H=$(git rev-parse HEAD); ST=$(git status --porcelain)
  snapshot tool.sh helper.sh "my dir/sub tool.sh"
  [ "$(git rev-parse HEAD)" = "$H" ] && [ "$(git branch --show-current)" = main ] \
    && [ "$(git status --porcelain)" = "$ST" ] && cmp -s .git/index "$ROOT/s1.idx"
}

case_snapshot_holds_running_files_not_secrets() {
  mklive s2; snapshot tool.sh helper.sh "my dir/sub tool.sh"
  [ "$(git show qa-snapshot:tool.sh)" = v2 ] && [ "$(git show qa-snapshot:helper.sh)" = h1 ] \
    && [ "$(git show 'qa-snapshot:my dir/sub tool.sh')" = s2 ] \
    && ! git cat-file -e qa-snapshot:secrets.env 2>/dev/null && ! git cat-file -e qa-snapshot:inbox.db 2>/dev/null
}

case_snapshot_tag_is_lightweight() {
  mklive s3; snapshot tool.sh helper.sh
  [ "$(git cat-file -t qa-snapshot)" = commit ]   # lightweight: refers straight to a commit
}

case_deploy_unmoved_from_dirty() {
  mklive d1; snapshot tool.sh helper.sh "my dir/sub tool.sh"; qa_commit d1 fixed
  g reset -q qa-snapshot
  # guard: status lists only the paths left out
  [ "$(git status --porcelain | sort)" = "$(printf '?? inbox.db\n?? secrets.env')" ] || return 1
  g merge -q --ff-only qa && [ "$(cat tool.sh)" = fixed ] && [ "$(cat secrets.env)" = KEY=x ]
}

case_deploy_unmoved_guard_detects_later_edit() {
  mklive d2; snapshot tool.sh helper.sh "my dir/sub tool.sh"; qa_commit d2 fixed
  echo v3 > tool.sh            # user edits running code after the snapshot
  g reset -q qa-snapshot
  [ "$(git status --porcelain | sort)" != "$(printf '?? inbox.db\n?? secrets.env')" ]   # guard must trip
}

case_deploy_moved_branch_rebase_onto() {
  mklive d3; snapshot tool.sh helper.sh "my dir/sub tool.sh"; qa_commit d3 fixed
  g add -A tool.sh helper.sh "my dir/sub tool.sh" note.md; g commit -qm auto     # auto-committer
  echo n2 > note.md; g commit -qam auto2
  git diff --quiet qa-snapshot main -- tool.sh helper.sh "my dir/sub tool.sh" || return 1
  g -C "$ROOT/wt-d3" rebase -q --onto main qa-snapshot qa || return 1
  [ "$(git rev-list --count main..qa)" = 1 ] || return 1                       # only our commit replayed
  g merge -q --ff-only qa && [ "$(cat tool.sh)" = fixed ] && [ "$(cat note.md)" = n2 ]
}

case_deploy_moved_guard_detects_changed_code() {
  mklive d4; snapshot tool.sh helper.sh; qa_commit d4 fixed
  echo v3 > tool.sh; g add -A tool.sh helper.sh; g commit -qm "user changed running code"
  ! git diff --quiet qa-snapshot main -- tool.sh helper.sh
}

case_rollback_reset_keep() {
  mklive r1; snapshot tool.sh helper.sh "my dir/sub tool.sh"; qa_commit r1 fixed
  g reset -q qa-snapshot; PRE=$(git rev-parse HEAD); g merge -q --ff-only qa
  g reset -q --keep "$PRE" && [ "$(cat tool.sh)" = v2 ] && [ "$(cat secrets.env)" = KEY=x ]
}

case_rollback_revert_ids_keeps_other_commits() {
  mklive r2; snapshot tool.sh helper.sh "my dir/sub tool.sh"; qa_commit r2 fix1; qa_commit r2 fix2
  g reset -q qa-snapshot; PRE=$(git rev-parse HEAD); g merge -q --ff-only qa
  QA_IDS=$(git rev-list "$PRE"..HEAD)                                   # newest first
  echo n9 > note.md; g commit -qam "auto: later note"                   # later commit must survive
  g revert --no-edit $QA_IDS >/dev/null && [ "$(cat tool.sh)" = v2 ] && [ "$(cat note.md)" = n9 ]
}

case_hook_patch_keeps_untracked_work() {
  mklive h1; snapshot tool.sh helper.sh; git worktree add -q "$ROOT/wt-h1" -b qa qa-snapshot
  cd "$ROOT/wt-h1"; echo fixed > tool.sh; echo t > new_test.sh
  git add -A && git diff --cached --binary > "$ROOT/h1.patch"
  git worktree add -q "$ROOT/wt-h1b" --detach qa-snapshot; cd "$ROOT/wt-h1b"
  git apply "$ROOT/h1.patch" && [ "$(cat tool.sh)" = fixed ] && [ "$(cat new_test.sh)" = t ]
}

for c in $(declare -F | awk '{print $3}' | grep '^case_'); do
  check "${c#case_}" "see log" "$c"
done
echo "passed $PASS, failed $FAIL"
if [ -n "$OUT" ]; then printf '{"passed":%d,"failed":%d,"cases":[%s]}\n' "$PASS" "$FAIL" "${RESULTS%,}" > "$OUT"; fi
[ "$FAIL" = 0 ]
