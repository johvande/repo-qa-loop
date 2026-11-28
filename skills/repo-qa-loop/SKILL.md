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
| **Usage context** | Who relies on it and what "bad output" looks like. Infer it during step 0 (README, logs, scheduler config, recent outputs), state it, ask only if you can't. |

Do the read-only orientation first, then ask everything in one message. Report in plain language.

**Urgent (output needed within hours)?** Drop scope, never safeguards: all of step 0, a mini baseline
on 2–3 copies of today's inputs, one red-test fix for the most likely cause, and hand the user the
output generated from copies (full paths in the QA dir). If the live job keeps producing bad output
meanwhile, ask whether to pause it. A deploy still needs a bar: write a one-line `BAR.md` for the
fix. Deploy per step 5 or leave it pending; offer the full loop after.

## 0. Orient, and protect what is live (before any edit)

- Find the clone, its git state, uncommitted work, and whether the working tree IS the running install
  (launchd/cron/systemd/services pointing at it). Read logs and recent outputs for concrete failures,
  with numbers.
- **If the tree is live**, never edit, create or check out anything in it, and never move its `HEAD`.
  Allowed there before step 5: read-only commands, `git worktree add` (to a path outside it),
  `.git/info/exclude`, and the snapshot tag. Nothing else.
- **The snapshot is a tag, never a checkout**, taken when no job is running.
  - Clean tree (or only non-tool files dirty, e.g. app state): `git tag qa-snapshot-YYYY-MM-DD HEAD`
    (lightweight, so `push.followTags` won't send it).
  - Uncommitted files are what is actually running, so they belong in the baseline. From
    `git status --porcelain`, choose the paths the tool needs (source, config templates); data,
    recordings, logs, DBs, caches, backups, binaries and secrets stay out and are reported. Scan the
    chosen files for secrets, then:
    ```bash
    BASE=$(git rev-parse HEAD); T=$(mktemp); rm -f "$T"   # BASE read once: an auto-commit can't slip in
    GIT_INDEX_FILE="$T" git read-tree "$BASE"
    GIT_INDEX_FILE="$T" git add -A -- <chosen paths>
    TREE=$(GIT_INDEX_FILE="$T" git write-tree); rm -f "$T"
    git tag qa-snapshot-YYYY-MM-DD "$(git commit-tree "$TREE" -p "$BASE" -m 'QA snapshot: files as running')"
    ```
  - The live branch, index and files stay untouched. Never move the tag: it is the rollback point.
  - Job running now: copy the live folder (minus secrets) to the QA dir, work there, tag in the next
    idle window and move the work onto a worktree from it.
- **Live tooling that runs git** (auto-commit/sync plugin, scheduled `pull`/`push`; grep scheduler
  targets for `git (commit|pull|push)`): whatever changes in the live folder gets committed and pushed,
  so a fast-forward there is a push. Check `push.default`/`push.followTags` so the tag and QA branch
  can't leak, time live git writes between its runs, and use `git --no-optional-locks` for reads.
- **Hooks:** worktrees share the live repo's hooks; read them before the first commit. Never bypass
  one (`--no-verify`, `-c core.hooksPath=...`). If a hook blocks a commit and your files pass its check
  on their own, check `git status` holds only your work, run
  `git add -A && git diff --cached --binary > ~/.cache/<repo>-qa/<cycle>.patch` in the worktree, stop
  committing and ask.
- **Not live:** record the starting commit as `<snapshot>`; commit or stash uncommitted work only after
  asking; skip step 5 and report the branch to merge. **No git:** ask before `git init`, or copy the
  directory as the baseline.
- **Worktrees** go in `~/.cache/<repo>-qa/wt/<name>`, outside the live folder and anything that syncs,
  indexes or mounts it: one on a QA branch, one detached at `<snapshot>` as the fixed baseline. This
  overrides superpowers:using-git-worktrees' `.worktrees/` default; skip its `.gitignore` commit, and
  its dependency install and tests until the isolation check passes (dependencies go into a fresh env
  in the worktree).
- **Isolate every run.** Before running anything from a worktree, find which config, data dir, lock
  and credentials it resolves to (env vars, `~/.config`, hard-coded paths) and point them at scratch
  copies, with uploads, notifications and external writes off, on the production interpreter
  (containers: their own compose project name and ports, so they can't replace the live one). Dry-run
  and confirm nothing under the live data dir changed and no live lock was taken. Same for step 5's
  live test run.
- Never move, delete or overwrite user data; feed the pipeline copies.
- Private data stays local: never in reports, commits, test names or fixtures, never to the web or
  to agents that don't need it. The pipeline's own existing calls (e.g. its model API) on copies are
  fine; a new destination is not.

## 1. Measure first: a bench with a baseline

- Build `tests/bench/` (in a repo whose content is user data, such as a notes vault, next to the tool,
  e.g. `ops/tests/`). Only synthetic cases and their results are committed.
  - **Synthetic cases** with known ground truth, generated by script, covering the known failure
    modes. No scriptable ground truth (e.g. search relevance): hand-label a small set.
  - **Real-data excerpts** in `~/.cache/<repo>-qa/` (it outlives the session; the scratchpad doesn't),
    each reproducing one observed failure, scored on proxy metrics (counts, coverage, loops, runtime).
    Read diffs, not only numbers. None available: say the bench is synthetic only.
  - **A runner** that runs any copy (baseline or branch) on the same cases and writes `results.json`
    to a given path; real-data results always under `~/.cache/<repo>-qa/`.
- Run and save the baseline. Write the bar to `BAR.md` now (e.g. no crashes, known failures fixed on
  real data, error metric under X, runtime not worse) so the loop terminates.

## 2. Fix loop: one behavior per cycle

REQUIRED SUB-SKILLS: superpowers:systematic-debugging, then superpowers:test-driven-development
(red, green, refactor, commit). Highest impact first. What this domain adds:

- Root cause from a minimal reproduction against the real tool. One variable per cycle; an unproven
  extra tweak waits until the bench can measure it.
- The red test asserts on output the user cares about (summary length, required sections), never on
  prompt or config text, with hand-derived expectations, never values computed by the code under test.
- Non-deterministic components (LLM, speech model): run the real model on scripted input, assert
  hand-derived thresholds, repeat to rule out variance. Mocking the model tests nothing; mock only
  slow or external edges.
- Code written before its test failed, including a fix against a test that passed immediately, is
  thrown away. The only test meant to pass as-is is a characterization test, added before
  refactoring untested code.
- Commit messages say what broke, why, and the evidence as numbers or synthetic stand-ins.
- Re-run the bench every few cycles; real-data numbers pick what's next. If several cycles don't move
  it toward the bar, stop and report the gap and options. Never lower the bar silently.
- Simplify as you go (dead code, duplicate paths, hard-coded paths, settings that silently do
  nothing), each behind a test. The `simplify` skill or `code-simplifier:code-simplifier` agent can
  propose candidates.

## 3. Agents for independent work

Per superpowers:dispatching-parallel-agents: give agents code and context, not your conclusions, and
no private data they don't need.

- Review `git diff <snapshot>..HEAD` with `pr-review-toolkit:code-reviewer` and
  `pr-review-toolkit:silent-failure-hunter` (or superpowers:requesting-code-review), plus the
  `security-review` skill. Reproduce each finding as a red test, then fix; if it doesn't reproduce,
  say why and leave the code.
- Tuning sweeps on their own copies with ground truth, reporting a table and a recommendation.

## 4. Before declaring done

REQUIRED SUB-SKILL: superpowers:verification-before-completion.

- Re-run the worst historical case (the one current safeguards exist for). A regression there
  outweighs every other gain.
- Check every entry point (scripts, apps, schedulers) against new assumptions (locks, races, formats
  other tools parse).
- Before/after table vs baseline on synthetic and real cases.
- Update CHANGELOG and config example only if they exist. List the migrations the live install needs
  (config, dependencies, rebuilds).

## 5. Deploy: only with consent, when idle, reversibly

- **Consent:** invoking this skill, `/repo-qa-loop` included, is not deploy consent; neither is general
  trust ("I trust you", "ship it"). Deploy only after the user says yes having seen the bar result,
  migrations, pre-deploy commit and rollback command. If live tooling pushes, say the deploy is a
  push; that yes then covers the push too.
- **Only when `BAR.md` is met.** Otherwise report the misses and options. Only the user changes the
  bar, as a dated note under the original criteria.
- **Window by install type.** Periodic job: right after a run, well before the next (durations from
  logs), or pause the scheduler if that's tighter than deploy plus tests. Always-on service: a
  low-traffic window; ask before restarting, health-check after. Auto-reloading folder (bind mount,
  watcher): the fast-forward is the deploy, so run suite and bench before it. Re-check locks and
  processes right before; never delete a lock or kill a running job.
- **Fast-forward the live branch:**
  1. Live branch moved since the snapshot: have the user pause any auto-committer (its settings are
     often tracked files in the live folder). `git diff --quiet qa-snapshot-YYYY-MM-DD <live-branch>
     -- <chosen paths>` must pass, else the running code changed: stop. In the worktree,
     `git rebase --onto <live-branch> qa-snapshot-YYYY-MM-DD <qa-branch>` (only your commits), re-run
     the suite. Skip 2.
  2. Not moved, snapshot from uncommitted files: `git reset qa-snapshot-YYYY-MM-DD` (moves the branch,
     keeps files); `git status --porcelain` must list only the paths left out, else stop.
  3. Record the tip as `<pre-deploy>`, `git merge --ff-only <qa-branch>`, run the full suite from the
     live folder (isolated). Before an auto-committer resumes, `git status --porcelain` must match the
     pre-deploy listing, or test output gets committed and pushed.
- **Rollback:** `git reset --keep <pre-deploy>`. If the live branch keeps getting commits, use
  `git revert --no-edit <your QA commit IDs, newest first>` so other commits survive; list the IDs
  after its first push cycle (a `pull --rebase` can rewrite them and interleave others' commits).
- Database schema or index changes on live data need their own plan, yes and reverse migration.
- Live config changes get a dated backup (`<file>.bak-YYYY-MM-DD`), in the QA dir if the folder syncs.
- Pushing, PRs, re-processing historical data and external services need their own yes; offer them
  as next steps (never superpowers:finishing-a-development-branch's local-merge option on the live
  branch).
- Clean up worktrees and private scratch copies; keep the snapshot tag and QA branch.

## Rationalizations

| Thought | Reality |
|---|---|
| "The user said ship it / I trust you" | Not consent and not a met bar. Report misses; deploy only on an informed yes |
| "Just `--no-verify`, the hook fails on a file I didn't touch" | Save the patch, stop, ask |
| "Switching the live folder to a snapshot branch is harmless" | Auto-committers commit and push onto it. Tag instead |
| "The worktree run is isolated" | Only repo files are. Check config, data, locks, credentials; dry-run |
| "No time for the bench" | Drop scope (hotfix path), not safeguards |
| "I'll write the test after the fix" | Throw the fix away; red test with hand-derived expectations first |

## Report

Plain language, short, no quotes from private data: what was wrong (evidence), what changed,
before/after numbers, what was deployed with the pre-deploy commit and rollback command, decisions
only the user can make, what's next.
