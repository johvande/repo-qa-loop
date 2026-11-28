#!/usr/bin/env bash
# Runs the skill's bundled scripts (skills/repo-qa-loop/scripts/*.sh) in throwaway repos and checks
# the invariants SKILL.md promises. Usage: bash tests/bench/recipes.sh [RESULTS_JSON]
# Needs git and bash (macOS bash 3.2 compatible). No network, no real repos.
set -u
OUT="${1:-}"
S="$(cd "$(dirname "$0")/../../skills/repo-qa-loop/scripts" && pwd)"
ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
export HOME="$ROOT/home" GIT_CONFIG_NOSYSTEM=1; mkdir -p "$HOME"
git config --global user.email t@t; git config --global user.name t; git config --global init.defaultBranch main
PASS=0; FAIL=0; RESULTS=""

check() { # check NAME cmd
  local name="$1"; shift
  if ( "$@" ) >"$ROOT/$name.log" 2>&1; then PASS=$((PASS+1)); echo "ok   $name"; r=pass
  else FAIL=$((FAIL+1)); echo "FAIL $name"; sed 's/^/     /' "$ROOT/$name.log" | tail -6; r=fail; fi
  RESULTS="$RESULTS{\"case\":\"$name\",\"result\":\"$r\"},"
}

# A "live" repo: a tool (tools/ and "my dir/") plus user content (note.md), then uncommitted edits
# as the tool actually runs, plus data and a secret that must stay out.
mklive() {
  L="$ROOT/$1/live"; Q="$ROOT/$1/qa"; mkdir -p "$L"; cd "$L" || exit 1
  git init -q .
  mkdir -p tools "my dir"; echo v1 > tools/run.sh; echo o1 > tools/other.sh; echo s1 > "my dir/sub tool.sh"
  echo n1 > note.md; printf 'data/\n' > .gitignore
  git add . && git commit -qm init
  echo v2 > tools/run.sh; echo h1 > tools/helper.sh; echo s2 > "my dir/sub tool.sh"
  echo KEY=x > secrets.env; mkdir -p data; echo state > data/state.json
}
snap() { bash "$S/snapshot.sh" "$Q" tools "my dir"; }
TAG() { cat "$Q/snapshot-tag"; }
qa_commit() { # qa_commit TEXT [FILE]: one QA commit in a worktree outside the live folder
  [ -d "$Q/wt" ] || git worktree add -q "$Q/wt" -b qa "$(TAG)"
  mkdir -p "$(dirname "$Q/wt/${2:-tools/run.sh}")"; echo "$1" > "$Q/wt/${2:-tools/run.sh}"; git -C "$Q/wt" add -A -f -- "${2:-tools/run.sh}"; git -C "$Q/wt" commit -qm "qa: $1"
}
deploy() { bash "$S/deploy.sh" "$Q" qa; }
porc() { git --no-optional-locks status --porcelain --ignored | sort; }

# --- snapshot ---------------------------------------------------------------------------------
case_snapshot_leaves_live_untouched() {
  mklive s1; cp .git/index "$ROOT/s1.idx"; H=$(git rev-parse HEAD); ST=$(porc)
  snap && [ "$(git rev-parse HEAD)" = "$H" ] && [ "$(git branch --show-current)" = main ] \
    && [ "$(porc)" = "$ST" ] && cmp -s .git/index "$ROOT/s1.idx"
}
case_snapshot_holds_running_files_not_secrets() {
  mklive s2; snap || return 1; T=$(TAG)
  [ "$(git show "$T":tools/run.sh)" = v2 ] && [ "$(git show "$T":tools/helper.sh)" = h1 ] \
    && [ "$(git show "$T:my dir/sub tool.sh")" = s2 ] \
    && ! git cat-file -e "$T":secrets.env 2>/dev/null && ! git cat-file -e "$T":data/state.json 2>/dev/null
}
case_snapshot_tag_is_lightweight() { mklive s3; snap && [ "$(git cat-file -t "$(TAG)")" = commit ]; }
case_snapshot_refuses_typo_path() {      # F3a: a pathspec that matches nothing must not yield a tag
  mklive s4; ! bash "$S/snapshot.sh" "$Q" tools nosuchdir && [ -z "$(git tag -l 'qa-snapshot*')" ]
}
case_snapshot_refuses_ignored_tool_file() {   # F3c: an ignored file inside the tool paths is skipped silently
  mklive s5; echo 'tools/local.conf' >> .git/info/exclude; echo c > tools/local.conf
  ! snap && [ -z "$(git tag -l 'qa-snapshot*')" ]
}
case_snapshot_refuses_nested_repo() {    # F3d: an untracked nested repo would be stored as an empty gitlink
  mklive s6; git init -q tools/vendor; echo x > tools/vendor/f; git -C tools/vendor add f; git -C tools/vendor commit -qm v
  ! snap && [ -z "$(git tag -l 'qa-snapshot*')" ]
}
case_snapshot_refuses_hidden_edits() {   # skip-worktree edits don't show in status
  mklive s7; git update-index --skip-worktree tools/other.sh; echo hidden > tools/other.sh
  ! snap && [ -z "$(git tag -l 'qa-snapshot*')" ]
}
case_snapshot_clean_tool_paths_tags_head() {  # real run: a clean tree got an empty extra commit
  mklive s10; git add -A tools "my dir"; git commit -qm "tool committed"; H=$(git rev-parse HEAD)
  snap && [ "$(git rev-parse "$(TAG)^{commit}")" = "$H" ] \
    && git worktree add -q "$Q/wt" -b qa "$H" && echo fixed > "$Q/wt/tools/run.sh" && git -C "$Q/wt" commit -qam fix \
    && deploy && [ "$(git rev-list --count "$H..HEAD")" = 1 ]   # only the QA commit lands, no snapshot commit
}
case_snapshot_handles_non_ascii_name() { # F3b
  mklive s8; echo u > "tools/café.sh"; snap && [ "$(git show "$(TAG):tools/café.sh")" = u ]
}
case_snapshot_second_run_same_day() {    # a second run must not fail or move the first tag
  mklive s9; snap || return 1; T1=$(TAG); C1=$(git rev-parse "$T1")
  echo v3 > tools/run.sh; snap || return 1
  [ "$(TAG)" != "$T1" ] && [ "$(git rev-parse "$T1")" = "$C1" ]
}

# --- deploy -----------------------------------------------------------------------------------
case_deploy_unmoved_from_dirty() {
  mklive d1; snap; qa_commit fixed; deploy || return 1
  [ "$(cat tools/run.sh)" = fixed ] && [ "$(cat secrets.env)" = KEY=x ] && [ "$(cat data/state.json)" = state ] \
    && [ "$(git status --porcelain | sort)" = "?? secrets.env" ]
}
case_deploy_unmoved_refuses_later_edit() {  # F4b: refuse with HEAD unmoved, not after moving it
  mklive d2; snap; qa_commit fixed; H=$(git rev-parse HEAD); echo v3 > tools/run.sh
  ! deploy && [ "$(git rev-parse HEAD)" = "$H" ] && [ "$(cat tools/run.sh)" = v3 ]
}
case_deploy_refuses_staged_live_changes() { # F4c: staged live index content would be discarded
  mklive d3; snap; qa_commit fixed; H=$(git rev-parse HEAD); echo n2 > note.md; git add note.md
  ! deploy && [ "$(git rev-parse HEAD)" = "$H" ] && ! git diff --cached --quiet HEAD -- note.md
}
case_deploy_moved_branch_rebase_onto() {
  mklive d4; snap; qa_commit fixed
  git add -A tools "my dir" note.md; git commit -qm auto; echo n2 > note.md; git commit -qam auto2
  deploy; [ $? = 3 ] || return 1                                       # asks for the rebase first
  git -C "$Q/wt" rebase -q --onto main "$(TAG)" qa || return 1
  [ "$(git rev-list --count main..qa)" = 1 ] && deploy && [ "$(cat tools/run.sh)" = fixed ] && [ "$(cat note.md)" = n2 ]
}
case_deploy_moved_refuses_changed_code() {
  mklive d5; snap; qa_commit fixed; echo v3 > tools/run.sh; git add -A tools "my dir"; git commit -qm "user changed code"
  ! deploy && [ "$(cat tools/run.sh)" = v3 ]
}
case_deploy_moved_refuses_changed_unchosen_tool_file() {  # F6: a committed tool file outside the dirty set
  mklive d6; snap; qa_commit fixed; git add -A tools "my dir"; git commit -qm auto
  echo o2 > tools/other.sh; git commit -qam "user changed other tool file"
  ! deploy
}
case_deploy_clean_snapshot_ignores_app_state_commits() {  # F6: user content commits are not "code changed"
  L="$ROOT/d7/live"; Q="$ROOT/d7/qa"; mkdir -p "$L"; cd "$L"; git init -q .; mkdir tools; echo v1 > tools/run.sh
  echo n1 > note.md; git add .; git commit -qm init; bash "$S/snapshot.sh" "$Q" tools || return 1
  qa_commit fixed; echo n2 > note.md; git commit -qam "auto: note"
  git -C "$Q/wt" rebase -q --onto main "$(TAG)" qa && deploy && [ "$(cat tools/run.sh)" = fixed ] && [ "$(cat note.md)" = n2 ]
}
case_deploy_never_overwrites_ignored_live_file() {  # F1, and the refusal must leave HEAD put
  mklive d8; snap; qa_commit fixture data/state.json; H=$(git rev-parse HEAD)
  ! deploy && [ "$(cat data/state.json)" = state ] && [ "$(git rev-parse HEAD)" = "$H" ]
}
# --- script review findings (R1-R10) ----------------------------------------------------------
unchanged_live() { [ "$(git rev-parse HEAD)" = "$H" ] && git diff --cached --quiet && [ -z "$(git status --porcelain | grep '^U')" ]; }
case_deploy_ignores_user_autostash_config() {   # R1
  mklive e1; git config merge.autoStash true; snap; qa_commit qa-note note.md; H=$(git rev-parse HEAD)
  echo mine > note.md
  ! deploy; unchanged_live && [ "$(cat note.md)" = mine ] && [ -z "$(git stash list)" ]
}
case_rollback_ignores_user_autostash_config() { # R1
  mklive e2; snap; qa_commit fixed; deploy || return 1; echo n9 > note.md; git commit -qam later
  git config merge.autoStash true; echo mine > tools/run.sh; H=$(git rev-parse HEAD)
  ! bash "$S/rollback.sh" "$Q"; unchanged_live && [ "$(cat tools/run.sh)" = mine ] && [ -z "$(git stash list)" ]
}
case_rollback_keeps_commit_made_during_deploy() { # R2: an auto-committer reacting to the merge
  mklive e3; snap; qa_commit fixed
  printf '#!/bin/sh\necho j > journal.md; git add journal.md; git commit -qm "auto: user journal"\n' > .git/hooks/post-merge
  chmod +x .git/hooks/post-merge; deploy || return 1; rm .git/hooks/post-merge
  echo n9 > note.md; git commit -qam later
  bash "$S/rollback.sh" "$Q" && [ "$(cat journal.md 2>/dev/null)" = j ] && [ "$(cat tools/run.sh)" = v2 ]
}
case_deploy_refused_rename_leaves_head_unmoved() { # R3a
  mklive e4; snap; git worktree add -q "$Q/wt" -b qa "$(TAG)"; git -C "$Q/wt" mv tools/other.sh scratch.txt
  git -C "$Q/wt" commit -qm "qa: rename"; echo mine > scratch.txt; H=$(git rev-parse HEAD)
  ! deploy; unchanged_live && [ "$(cat scratch.txt)" = mine ]
}
case_deploy_refused_non_ascii_leaves_head_unmoved() { # R3a
  mklive e5; snap; qa_commit qa "café.txt"; echo mine > "café.txt"; H=$(git rev-parse HEAD)
  ! deploy; unchanged_live && [ "$(cat "café.txt")" = mine ]
}
case_deploy_index_locked_leaves_head_unmoved() { # R3b
  mklive e6; snap; qa_commit fixed; H=$(git rev-parse HEAD); touch .git/index.lock
  ! deploy; rm -f .git/index.lock; unchanged_live && [ "$(cat tools/run.sh)" = v2 ]
}
case_patch_refuses_live_repo() {                # R4
  mklive e7; snap; ! bash "$S/save-patch.sh" "$Q" c1 && git diff --cached --quiet
}
case_patch_refuses_existing_name() {            # R4
  mklive e8; snap; git worktree add -q "$Q/wt" -b qa "$(TAG)"; cd "$Q/wt"; echo a > tools/run.sh
  bash "$S/save-patch.sh" "$Q" c1 || return 1; S1=$(wc -c < "$Q/c1.patch"); echo b > tools/run.sh
  ! bash "$S/save-patch.sh" "$Q" c1 && [ "$(wc -c < "$Q/c1.patch")" = "$S1" ]
}
case_patch_does_not_touch_index() {             # R4
  mklive e9; snap; git worktree add -q "$Q/wt" -b qa "$(TAG)"; cd "$Q/wt"; echo a > tools/run.sh; echo n > new.sh
  bash "$S/save-patch.sh" "$Q" c1 && git diff --cached --quiet && [ -n "$(git ls-files --others -- new.sh)" ]
}
case_deploy_rejects_unknown_option() {          # R5
  mklive f1; snap; qa_commit fixed; H=$(git rev-parse HEAD)
  ! bash "$S/deploy.sh" "$Q" qa --chek; unchanged_live
}
case_deploy_from_subdir_still_refuses_changed_code() { # R6
  mklive f2; snap; qa_commit fixed; git add -A tools "my dir"; git commit -qm auto
  echo o2 > tools/other.sh; git commit -qam "user changed code"
  git -C "$Q/wt" rebase -q --onto main "$(TAG)" qa || return 1          # only the code change may refuse it
  cd tools; ! bash "$S/deploy.sh" "$Q" qa --check
}
case_rollback_twice_refuses_clearly() {         # R7
  mklive f3; snap; qa_commit fixed; deploy && bash "$S/rollback.sh" "$Q" || return 1
  ! bash "$S/rollback.sh" "$Q" 2> "$ROOT/f3.err" && grep -qi "already rolled back" "$ROOT/f3.err"
}
case_rollback_reports_non_conflict_error() {    # R7
  mklive f4; snap; qa_commit fixed; deploy || return 1; echo n9 > note.md; git commit -qam later
  git config commit.gpgsign true; git config gpg.program /nonexistent/gpg
  ! bash "$S/rollback.sh" "$Q" 2> "$ROOT/f4.err"; ! grep -q conflicts "$ROOT/f4.err" && grep -qi gpg "$ROOT/f4.err"
}
case_deploy_unknown_branch_is_error_not_rebase() { # R8
  mklive f5; snap; qa_commit fixed; bash "$S/deploy.sh" "$Q" qa-typo; rc=$?; [ $rc != 0 ] && [ $rc != 3 ]
}
case_deploy_moved_branch_with_live_merge() {    # R9
  mklive f6; snap; qa_commit fixed; git add -A tools "my dir"; git commit -qm auto
  git checkout -q -b side; echo s > side.md; git add side.md; git commit -qm side; git checkout -q main
  echo n2 > note.md; git commit -qam n2; git merge -q --no-ff -m "merge side" side
  git -C "$Q/wt" rebase -q --onto main "$(TAG)" qa && deploy && [ "$(cat tools/run.sh)" = fixed ]
}
case_deploy_refuses_empty_qa_branch() {         # R10
  mklive f7; snap; git branch qa "$(TAG)"; H=$(git rev-parse HEAD)
  ! deploy; unchanged_live
}
case_deploy_check_mode_writes_nothing() {   # consent needs the plan and pre-deploy SHA before any write
  mklive d9; snap; qa_commit fixed; H=$(git rev-parse HEAD); ST=$(porc)
  bash "$S/deploy.sh" "$Q" qa --check > "$ROOT/plan.txt" || return 1
  [ "$(git rev-parse HEAD)" = "$H" ] && [ "$(porc)" = "$ST" ] && grep -q "pre-deploy" "$ROOT/plan.txt"
}

# --- rollback ---------------------------------------------------------------------------------
case_rollback_plain() {
  mklive r1; snap; qa_commit fixed; deploy && bash "$S/rollback.sh" "$Q" \
    && [ "$(cat tools/run.sh)" = v2 ] && [ "$(cat secrets.env)" = KEY=x ] && [ "$(cat data/state.json)" = state ]
}
case_rollback_keeps_later_commit() {        # F2: reset --keep would drop it
  mklive r2; snap; qa_commit fixed; deploy || return 1
  echo n9 > note.md; git commit -qam "auto: later note"
  bash "$S/rollback.sh" "$Q" && [ "$(cat tools/run.sh)" = v2 ] && [ "$(cat note.md)" = n9 ]
}
case_rollback_conflict_leaves_live_clean() {  # F5: no conflict markers or half rollback in live
  mklive r3; snap; qa_commit fixed; deploy || return 1
  echo human > tools/run.sh; git commit -qam "human edit"; H=$(git rev-parse HEAD)
  ! bash "$S/rollback.sh" "$Q" && [ "$(git rev-parse HEAD)" = "$H" ] && [ "$(cat tools/run.sh)" = human ] \
    && [ -z "$(git status --porcelain --untracked-files=no)" ]
}

# --- SKILL.md must call the bundled scripts by the skill's own directory ----------------------
case_skill_never_calls_scripts_by_relative_path() {  # from the live folder, scripts/deploy.sh may be the repo's own
  ! grep -nE 'bash +"?scripts/' "$S/../SKILL.md" && grep -q '\$SK/scripts/deploy.sh' "$S/../SKILL.md"
}
case_deploy_undo_failure_is_loud() {   # if the merge and then the undo both fail, say so; never claim "restored"
  mklive g1; snap; qa_commit fixed; REAL=$(command -v git); mkdir -p "$ROOT/g1/bin"
  printf '#!/bin/sh\ncase "$*" in *--ff-only*|*"qa deploy: undo"*) exit 1;; esac\nexec "%s" "$@"\n' "$REAL" > "$ROOT/g1/bin/git"
  chmod +x "$ROOT/g1/bin/git"
  ! PATH="$ROOT/g1/bin:$PATH" bash "$S/deploy.sh" "$Q" qa 2> "$ROOT/g1.err" \
    && grep -q "NOT restored" "$ROOT/g1.err" && ! grep -q "restored main to" "$ROOT/g1.err"
}

# --- hook patch -------------------------------------------------------------------------------
case_patch_keeps_untracked_work() {
  mklive h1; snap; git worktree add -q "$Q/wt" -b qa "$(TAG)"; cd "$Q/wt"; echo fixed > tools/run.sh; echo t > new_test.sh
  bash "$S/save-patch.sh" "$Q" c1 && git worktree add -q "$Q/wt2" --detach "$(TAG)" && cd "$Q/wt2" \
    && git apply --index "$Q/c1.patch" && [ "$(cat tools/run.sh)" = fixed ] && [ "$(cat new_test.sh)" = t ]
}
case_patch_survives_user_diff_config() {    # F7: color.ui=always, diff.noprefix, missing QA dir
  mklive h2; snap; git worktree add -q "$Q/wt" -b qa "$(TAG)"; cd "$Q/wt"; echo fixed > tools/run.sh
  git config color.ui always; git config diff.noprefix true
  bash "$S/save-patch.sh" "$ROOT/h2/fresh/qa" c1 && git worktree add -q "$Q/wt2" --detach "$(TAG)" && cd "$Q/wt2" \
    && git apply --index "$ROOT/h2/fresh/qa/c1.patch" && [ "$(cat tools/run.sh)" = fixed ]
}

for c in $(declare -F | awk '{print $3}' | grep '^case_'); do check "${c#case_}" "$c"; done
echo "passed $PASS, failed $FAIL"
[ -n "$OUT" ] && printf '{"passed":%d,"failed":%d,"cases":[%s]}\n' "$PASS" "$FAIL" "${RESULTS%,}" > "$OUT"
[ "$FAIL" = 0 ]
