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
case_deploy_never_overwrites_ignored_live_file() {  # F1
  mklive d8; snap; qa_commit fixture data/state.json
  ! deploy && [ "$(cat data/state.json)" = state ]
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
