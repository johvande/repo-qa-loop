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
- **If the tree is live**, never edit tracked files in it. Git operations allowed in the live folder:
  read-only commands, `git worktree add`, `.git/info/exclude`, and the snapshot. The snapshot, only
  when no job is running: `git switch -c qa-snapshot-YYYY-MM-DD` (file contents unchanged), stage
  everything except backups, compiled binaries and secrets (leave them unstaged or list them in
  `.git/info/exclude`, never in `.gitignore`), and commit. Scan the diff for secrets first; if it
  finds any, leave that file uncommitted and tell the user. The live folder stays on that snapshot.
- **Job running, so no snapshot yet:** copy the live folder (including uncommitted files, excluding
  secrets) to the QA dir and work there. Take the snapshot in the next idle window and move the work
  onto a worktree branched from it. The uncommitted files are what is actually running: the baseline
  is the snapshot, not `HEAD`.
- **If the tree is not live**, still record the starting commit as `<snapshot>`. Commit or stash
  uncommitted work only after asking. Step 5's deploy is skipped: report the branch for the user to
  merge.
- **No git at all:** ask before `git init`, or copy the directory as the baseline.
- Do all work in a separate `git worktree` on a QA branch (REQUIRED SUB-SKILL:
  superpowers:using-git-worktrees). Keep a second detached worktree at `<snapshot>` as the fixed
  baseline.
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
    `results.json`.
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
- A test that passes immediately proves nothing: tighten it or drop it.
- Mock only slow or external edges (notifications, network). Assert on real outputs.
- Before refactoring a path that has no test, add a characterization test that passes as-is.
- Re-run the bench after each few cycles; real-data numbers decide what is next.
- If several cycles in a row don't move the bench toward the bar, stop and report the gap and the
  options. Never lower the bar silently.
- Simplify as you go: dead code, duplicate paths merged behind tests, hard-coded paths, and config
  that silently does nothing (verify each setting actually takes effect). The `simplify` skill or the
  `code-simplifier` agent can propose candidates; each still lands behind a test.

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
- Update CHANGELOG and the config example. List the migrations the live install needs: config changes,
  dependency installs, rebuilds (venv, compiled binaries the scheduler runs).

## 5. Deploy only when idle, and reversibly

If this skill was not invoked explicitly by the user (`/repo-qa-loop`), confirm before deploying.
General trust ("I trust you", "don't ask me anything") is not a deploy confirmation.

- Deploy right after a run finishes and well before the next scheduled one (estimate run duration
  from log timestamps), or pause the scheduler and re-enable it afterwards. If the window is shorter
  than the deploy plus test run, pause the scheduler. Re-check locks and processes immediately before acting; never delete a lock
  or kill a running job.
- Record the pre-deploy commit. Fast-forward the live branch to the QA branch (`git merge --ff-only`),
  then run the full test suite from the live folder (isolated per step 0).
- Apply live config changes with a dated backup (`<file>.bak-YYYY-MM-DD`).
- Put the exact rollback command in the report.
- Don't push, open PRs, re-process historical data, or touch external services without asking. Offer
  these as next steps (superpowers:finishing-a-development-branch).
- Clean up worktrees and private scratch copies. Keep the snapshot and QA branches: they are the
  rollback point.

## Common mistakes

| Mistake | Instead |
|---|---|
| Editing or copying a fix into the live folder | Snapshot branch is the only live-folder git change; all edits in a worktree; deploy by fast-forward |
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
