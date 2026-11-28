---
name: repo-qa-loop
description: Use when asked to QA, harden or iteratively improve a whole repo or tool toward a quality goal (accuracy, transcription fidelity, search relevance, reliability) until it is good enough for daily use, often alongside simplifying the code — especially when the working tree may be a live install run by launchd/cron/systemd or the pipeline processes private recordings, documents or customer data. Not for single PR reviews or one-off fixes.
argument-hint: "<repo path or GitHub name> \"<quality goal>\" [usage context]"
---

# Repo QA loop

Protect the live install, measure before touching anything, fix test-first in small committed cycles,
use agents for independent work, and stop at a written "good enough as a daily tool" bar.

## Inputs

| Input | How to get it |
|---|---|
| **Repo** | From the arguments; default to the current directory if it is a git repo. If only a GitHub name is given and no local clone exists, ask where to clone it (a fresh clone is not live). |
| **Quality goal** | From the arguments or request. If not given, ask. Never infer it: it defines the bench, the bar and the whole loop. |
| **Usage context** | How it is used day to day, who relies on it, what "bad output" looks like. Infer it during the read-only part of step 0 (README, logs, scheduler config, recent outputs), state it, and ask only if it can't be inferred. |

Do the read-only orientation before asking, and ask everything in one message. Report in plain
language throughout.

## Urgent request? Hotfix first, loop after

If the user needs working output soon (a deadline in minutes or hours), split the work:

1. **Hotfix:** all of step 0 (protection and isolation are never optional), a mini baseline on 2–3
   copies of today's real inputs instead of the full bench, then step 2 for the single most likely
   cause only: one-variable change, one red test on the output. Hand the user the output they need
   directly (files generated from copies, written to the durable QA dir from step 1, full paths
   given), so they don't wait on the scheduler. Deploy per step 5 only if the idle window allows;
   otherwise leave it pending.
2. **Loop:** offer the full bench and steps 1–5 as the follow-up. Don't drop the safeguards to save
   time; drop scope.

## 0. Orient, and protect what is live (before any edit)

- Find the local clone, its git state, uncommitted work, and whether the working tree IS the running
  install (launchd/cron/systemd/services pointing at it). Read logs, state and recent real outputs to
  find concrete failures (with numbers), not guesses.
- **If the tree is live**, never edit tracked files in it, never switch its branch or move its
  `HEAD`, and never create files in it. Live-folder git operations allowed before step 5: read-only
  commands, `git worktree add` (to a path outside the folder), `.git/info/exclude`, and the snapshot
  tag. Nothing else.
- **The snapshot is a tag, never a checkout.** Only when no job is running.
  - Clean tree: `git tag qa-snapshot-YYYY-MM-DD HEAD`.
  - Uncommitted files (they are what is actually running, so the baseline is the snapshot, not
    `HEAD`): run `git status --porcelain` and choose the paths the tool needs (source, config
    templates). Data, recordings, logs, DBs, caches, backups, binaries and secrets stay out; report
    them. Scan the chosen files for secrets, then:
    ```bash
    BASE=$(git rev-parse HEAD); T=$(mktemp); rm -f "$T"
    GIT_INDEX_FILE="$T" git read-tree "$BASE"
    GIT_INDEX_FILE="$T" git add -A -- <chosen paths>
    TREE=$(GIT_INDEX_FILE="$T" git write-tree); rm -f "$T"
    git tag qa-snapshot-YYYY-MM-DD "$(git commit-tree "$TREE" -p "$BASE" -m 'QA snapshot: files as running')"
    ```
    (`BASE` is read once so a concurrent auto-commit can't slip in between.)
    The live branch, index and files stay untouched. Never move the tag: it is the rollback point.
- **Live tooling that runs git** (an auto-commit/sync plugin, a scheduled `git pull`/`push`): grep
  the scheduler targets and scripts for `git (commit|pull|push)`. Anything that changes in the live
  folder will be committed and pushed for you, so a fast-forward there is also a push. Check
  `push.default` and `push.followTags` so the tag and QA branch can't leak. Treat its run interval
  as a job for timing live git writes. Prefix live read-only commands with `git --no-optional-locks`
  so they don't take its lock.
- **Hooks:** worktrees share the live repo's hooks (`.git/hooks`, `core.hooksPath`); read them before
  the first commit. Never bypass one (`--no-verify`, `-c core.hooksPath=...`). If a hook blocks a
  commit for reasons outside your change (check: your files pass the hook's check on their own), run
  `git add -A && git diff --cached --binary > ~/.cache/<repo>-qa/<cycle>.patch` in the worktree, stop
  committing and ask.
- **Job running, so no snapshot yet:** copy the live folder (including uncommitted files, excluding
  secrets) to the QA dir and work there. Tag the snapshot in the next idle window and move the work
  onto a worktree branched from it.
- **If the tree is not live**, still record the starting commit as `<snapshot>`. Commit or stash
  uncommitted work only after asking. Step 5's deploy is skipped: report the branch for the user to
  merge.
- **No git at all:** ask before `git init`, or copy the directory as the baseline.
- Do all work in a separate `git worktree` on a QA branch at `~/.cache/<repo>-qa/wt/<name>`, outside
  the live folder and anything that syncs, indexes or mounts it. Keep a second detached worktree at
  `<snapshot>` as the fixed baseline. (superpowers:using-git-worktrees covers the mechanics, but this
  path overrides its `.worktrees/` default; skip its `.gitignore` commit, and its dependency install
  and baseline tests until the isolation check below passes. Dependencies go into a fresh env in the
  worktree.)
- **Isolate every run.** A worktree only protects files inside the repo. Before running anything from
  a worktree, check which config, data dir, lock file and credentials it resolves to (env vars,
  `~/.config`, hard-coded absolute paths) and point all of them at scratch copies, with
  uploads/notifications/external writes off, using the production interpreter and versions. Confirm
  with a dry run that nothing under the live data dir changed (listing or mtimes before/after) and no
  live lock was taken. The same applies to the test suite run from the live folder in step 5.
- Never move, delete or overwrite user data. Feed the pipeline copies.
- Private data (recordings, documents, customer content) stays local: never quote it in reports,
  commits, test names or fixtures; never send it to the web or to agents that don't need it. Running
  the pipeline's own existing calls on copies (e.g. its model API) is fine; it already sends that data
  there in production. Adding a new destination is not.

## 1. Measure first: a bench with a baseline

- Build `tests/bench/` in the repo (only synthetic cases and their results are committed):
  - **Synthetic cases** with known ground truth, generated by script (e.g. TTS audio, generated
    documents), covering the known failure modes, so a real error metric exists. For goals without
    scriptable ground truth (e.g. search relevance), hand-label a small set.
  - **Real-data excerpts** kept in a dedicated dir outside the repo that outlives the session (e.g.
    `~/.cache/<repo>-qa/`, not the session scratchpad), each chosen to reproduce one observed failure,
    scored on proxy metrics (counts, coverage, loops, flags per minute, runtime). Their results stay
    there too. Read diffs, not only numbers. No real data or logs available: the bench is synthetic
    only; say so in the bar and the report.
  - **A runner** that executes any repo copy (baseline or branch) on the same cases and writes
    `results.json` to a path it is given; real-data results always go under `~/.cache/<repo>-qa/`.
  - If the repo's content is user data (a notes vault), put the bench next to the tool (e.g.
    `ops/tests/`), not at the root.
- Run the baseline once, save it, and compare every change against it.
- Write the "good enough" bar to `tests/bench/BAR.md` now (example: no crashes on any case, the known
  failures fixed on real data, the error metric under X, review noise under Y per unit, runtime not
  worse) so the loop terminates.

## 2. Fix loop: test-driven, one behavior per cycle

REQUIRED SUB-SKILLS: superpowers:systematic-debugging (step 1 below),
superpowers:test-driven-development (steps 2–4).

For each problem, highest impact first:

1. Find the root cause with a minimal reproduction against the real tool (not a guess). Change one
   variable at a time; a second unproven tweak (e.g. a parameter bump "while we're at it") waits until
   the bench can measure it.
2. **RED:** write one test for the behavior, asserting on the output the user cares about (e.g. summary
   length and required sections from a scripted input), not on implementation text such as the
   contents of a prompt or config string. Use hand-derived expectations (literals, scripted ground
   truth), never values computed by the code under test. Run it and watch it fail for the right
   reason. For a non-deterministic component (an LLM, a speech model), run the real model on scripted
   input and assert hand-derived thresholds (length floor, required items present); run it a few times
   to rule out variance. Mocking the model away tests nothing.
3. **GREEN:** write the minimal code that passes. Run the whole suite.
4. **REFACTOR** while green, then commit with a message saying what broke, why, and the evidence (as
   numbers or synthetic stand-ins, never private content).

Rules:

- No production code without a failing test first. If you wrote code before the test, throw it away
  and redo it test-first.
- A test that passes immediately proves nothing: tighten it or drop it, and throw away any fix
  written against it. (A characterization test, below, is the one test meant to pass as-is.)
- Mock only slow or external edges (notifications, network). Assert on real outputs.
- Before refactoring a path that has no test, add a characterization test that passes as-is.
- Re-run the bench after each few cycles; real-data numbers decide what is next.
- If several cycles in a row don't move the bench toward the bar, stop and report the gap and the
  options. Never lower the bar silently.
- Simplify as you go: dead code, duplicate paths merged behind tests, hard-coded paths, and config
  that silently does nothing (verify each setting actually takes effect). The `simplify` skill or the
  `code-simplifier:code-simplifier` agent can propose candidates; each still lands behind a test.

## 3. Use agents for independent work (in parallel with the loop)

See superpowers:dispatching-parallel-agents. Give agents the code and context, not your conclusions,
and no private data they don't need.

- A read-only code reviewer on `git diff <snapshot>..HEAD` (superpowers:requesting-code-review, or the
  `pr-review-toolkit:code-reviewer` and `pr-review-toolkit:silent-failure-hunter` agents). Turn each
  confirmed finding into a red test, then fix it.
- Tuning or research jobs that don't touch files you are editing (parameter sweeps on their own
  copies, with ground truth), reporting tables and a recommendation.
- Security review (the `security-review` skill) findings are treated the same way: reproduce, then
  fix test-first. If it can't be reproduced, say why and don't change code.

## 4. Before declaring done

REQUIRED SUB-SKILL: superpowers:verification-before-completion.

- Re-run the known worst historical case (the one the current safeguards were added for) on the new
  code. A regression there outweighs every other gain.
- Check every entry point (scripts, apps, schedulers) against new assumptions (locks, races, file
  formats that other tools parse).
- Final bench vs baseline: a before/after table on synthetic and real cases.
- Update CHANGELOG and the config example if they exist (don't create them). List the migrations the live install needs: config changes,
  dependency installs, rebuilds (venv, compiled binaries the scheduler runs).

## 5. Deploy only when idle, and reversibly

If this skill was not invoked explicitly by the user (`/repo-qa-loop`), confirm before deploying.
General trust ("I trust you", "don't ask me anything", "ship it") is not a deploy confirmation.

- **Deploy only when `BAR.md` is met.** If it isn't, report which criteria miss and the options. Only
  the user changes the bar: add their decision as a dated note under the original criteria, never
  overwrite them.
- **Pick the window by install type.** Periodic job: right after a run finishes and well before the
  next (estimate run duration from log timestamps), or pause the scheduler if the window is shorter
  than deploy plus test run. Always-on service: a low-traffic window from the logs; ask before
  restarting it, health-check after. If the live folder auto-reloads (bind mount, file watcher), the
  fast-forward is the deploy: run the full suite and bench before it, not after. Re-check locks and
  processes immediately before acting; never delete a lock or kill a running job.
- **Fast-forward the live branch** (it never left its branch, per step 0):
  1. Live branch has moved since the snapshot (auto-commit, or the user committed): have the user
     pause any auto-committer (its settings often live in tracked files in the live folder, so don't
     edit them yourself). `git diff --quiet qa-snapshot-YYYY-MM-DD <live-branch> -- <chosen paths>`
     must pass, or the running code changed since the snapshot: stop. Then in the worktree:
     `git rebase --onto <live-branch> qa-snapshot-YYYY-MM-DD <qa-branch>` (replays only your commits)
     and re-run the suite. Skip 2.
  2. Live branch has not moved, and the snapshot was taken from uncommitted files:
     `git reset qa-snapshot-YYYY-MM-DD` (moves the branch, keeps the files). `git status --porcelain`
     must now list only the paths you left out; anything else means the files changed since the
     snapshot, so stop.
  3. Record the live tip as `<pre-deploy>`, `git merge --ff-only <qa-branch>`, then run the full test
     suite from the live folder (isolated per step 0). Before resuming an auto-committer,
     `git status --porcelain` must match the pre-deploy listing (no caches or test output), or those
     get committed and pushed.
- **Rollback command for the report:** `git reset --keep <pre-deploy>`. If the live branch keeps
  getting commits (auto-commit), use `git revert --no-edit <pre-deploy>..<deployed>` instead, so later
  commits survive; take both IDs after its first push cycle, since a `pull --rebase` can rewrite them.
- Apply live config changes with a dated backup (`<file>.bak-YYYY-MM-DD`), kept in the QA dir if the
  live folder is synced or auto-committed.
- Don't push, open PRs, re-process historical data, or touch external services without asking. When
  live tooling pushes (step 0), the deploy is a push: confirm first, even under `/repo-qa-loop`. Offer
  these as next steps (superpowers:finishing-a-development-branch, but never its local-merge option on
  the live branch).
- Clean up worktrees and private scratch copies. Keep the snapshot tag and QA branch: they are the
  rollback point.

## Common mistakes

| Mistake | Instead |
|---|---|
| Editing or copying a fix into the live folder | Snapshot tag is the only live-folder git change before deploy; all edits in a worktree outside it; deploy by fast-forward |
| Switching the live folder to a snapshot branch | Tag the snapshot; the live folder never changes branch (auto-committers would commit and push onto it) |
| Bypassing a hook that blocks a commit (`--no-verify`, `core.hooksPath`) | Save the patch, stop the cycle, ask |
| Shipping below the bar because the user said "ship it" | Report the misses; the user changes the bar in writing |
| Assuming a worktree run is isolated | Check config, data dirs, locks and credentials it resolves to; dry-run and diff the live data dir |
| Fixing before a baseline exists | Bench and save baseline first; nothing to compare against otherwise |
| Test asserts on prompt/config text | Assert on the output behavior the user cares about |
| Tests written after the fix, with expected values copied from output | Delete the fix; red test with hand-derived expectations first |
| Bundling an unproven tweak with the fix | One variable per cycle; measure the tweak later |
| Judging only by synthetic numbers | Real-data excerpts decide priority; read the diffs |
| Looping without an end | `BAR.md` in step 1; stop when met, or report when stuck |
| Dropping safeguards under a deadline | Drop scope (hotfix first), keep the safeguards |
| Deploying while a job runs | Deploy in the idle window right after a run, or pause the scheduler |

## Report

Plain language, short:

1. What was wrong (with evidence)
2. What changed
3. Before/after numbers
4. What was deployed, the pre-deploy commit, and the rollback command
5. What needs a decision from the user (questions only they can answer)
6. What's next

No quotes from private data.
