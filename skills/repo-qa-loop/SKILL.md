---
name: repo-qa-loop
description: Use when asked to QA, harden or iteratively improve a whole repo or tool toward a quality goal (accuracy, transcription fidelity, search relevance, reliability) until it is good enough for daily use, often alongside simplifying the code — especially when the working tree may be a live install run by launchd/cron/systemd or the pipeline processes private recordings, documents or customer data. Not for single PR reviews or one-off fixes.
argument-hint: "<repo path or GitHub name> \"<quality goal>\" [usage context]"
---

# Repo QA loop

Protect the live install, measure first, fix test-first in small commits, use agents for independent
review, and stop at a written "good enough for daily use" bar.

## Inputs

| Input | How to get it |
|---|---|
| **Repo** | From the arguments, else the current directory if it is a git repo. GitHub name with no local clone: ask where to clone it. |
| **Quality goal** | From the arguments or request. If not given, ask. Never infer it: it defines the bench and the bar. |
| **Usage context** | Who relies on it and what "bad output" looks like. Infer it during step 0 (README, logs, scheduler, outputs), state it, ask only if you can't. |

Orient read-only first, then ask everything in one message, in plain language.

**Urgent (output needed within hours)?** Drop scope, never safeguards: all of step 0, a mini baseline
on 2–3 copies of today's inputs, one red-test fix for the most likely cause, and hand the user the
output generated from copies, with full paths. If the live job keeps producing bad output,
ask whether to pause it. A deploy still needs a bar: write a one-line `BAR.md` for the
fix. Deploy per step 5 or leave it pending; offer the full loop after.

## 0. Orient, and protect what is live (before any edit)

- Find the clone, its git state, uncommitted work, and whether the working tree IS the running install
  (launchd/cron/systemd/services pointing at it). Read logs and recent outputs for concrete failures,
  with numbers.
- **If the tree is live**, never edit, create or check out anything in it, and never move its `HEAD`.
  Allowed there before step 5: read-only commands, `git worktree add` (to a path outside it),
  `.git/info/exclude`, and the snapshot tag. Nothing else.
- **Earlier run?** List `qa-snapshot-*` tags, QA branches, `git worktree list` and `~/.cache/<repo>-qa/`;
  if any exist, report them and ask whether to resume or start fresh.
- **Scripts:** set `SK` to this skill's base directory (shown when it loads) and always run
  `bash "$SK/scripts/<name>.sh"`, never a relative `scripts/` path: the repo may have its own.
- **The snapshot is a tag, never a checkout**, taken when no job is running. Pick the tool paths
  (code, config templates; not data, secrets or user content), scan their uncommitted files for
  secrets, then from the live folder: `bash "$SK/scripts/snapshot.sh" ~/.cache/<repo>-qa <tool path>...`.
  It tags what is running, uncommitted files included, leaving the live folder untouched. If it
  refuses, fix the cause; never move a tag. Report what it left out.
  - Job running now: copy only the tool paths (not data) to the QA dir, make no fix commits there,
    snapshot in the next idle window and redo the work on a worktree from the tag.
- **Live tooling that runs git** (auto-commit/sync plugin, scheduled `pull`/`push`; grep scheduler
  targets for `git (commit|pull|push)`): whatever changes in the live folder gets committed and pushed,
  so a fast-forward there is a push. Check `git config --get-regexp '^(push\.|remote\..*\.(push|mirror))'`
  and the tool's `--tags`/`--all` flags so the tag and QA branch can't leak, time live git writes
  between its runs, and use `git --no-optional-locks` for reads.
- **Hooks:** worktrees share the live repo's hooks; read them before the first commit. Never bypass
  one (`--no-verify`, `-c core.hooksPath=...`). If a hook blocks a commit and your files pass its check
  on their own, check `git status` holds only your work, run
  `bash "$SK/scripts/save-patch.sh" ~/.cache/<repo>-qa <cycle>` in the worktree, stop committing and ask.
- **Not live:** tag the starting commit as the snapshot; commit or stash uncommitted work only after
  asking; skip step 5 and report the branch to merge. **No git:** ask before `git init`, or copy the
  directory as the baseline.
- **Worktrees** go in `~/.cache/<repo>-qa/wt/<name>`, outside the live folder and anything that syncs,
  indexes or mounts it: one on a QA branch, one detached at the tag as the baseline. Use only
  `git worktree add <that path>`, never a built-in worktree tool or superpowers:using-git-worktrees'
  defaults (inside the repo, a `.gitignore` commit, or falling back to the current folder). If it
  fails, stop and ask. Dependencies go into a fresh env there, with production's interpreter version;
  confirm the code under test imports from the worktree (an editable install can load the live copy).
- **Isolate every run.** Before running anything from a worktree, find which config, data dir, lock
  and credentials it resolves to (env vars, `~/.config`, hard-coded paths) and point them at scratch
  copies, with uploads, notifications and external writes off (containers: their own compose project
  name and ports). Dry-run and confirm nothing under the live data dir changed and no live lock was
  taken. Same for step 5's live test run.
- Never move, delete or overwrite user data; feed the pipeline copies. Private data stays local: never in reports, commits, test names or fixtures, never to the web or
  to agents that don't need it. The pipeline's own existing calls (e.g. its model API) on copies are
  fine; a new destination is not.

## 1. Measure first: a bench with a baseline

- Build `tests/bench/` (in a repo whose content is user data, such as a notes vault, next to the tool,
  e.g. `ops/tests/`). Only synthetic cases and their results are committed.
  - **Synthetic cases** with known ground truth, generated by script, covering the known failure
    modes. No scriptable ground truth (e.g. search relevance): hand-label a small set.
  - **Real-data excerpts** in `~/.cache/<repo>-qa/` (not the session scratchpad),
    each reproducing one observed failure, scored on proxy metrics (counts, coverage, loops, runtime).
    Strip or pseudonymize names, emails and other identifiers unless the failure depends on them, and
    ask before extracting customer data. Read diffs, not only numbers. None available: say the bench is synthetic only.
  - **A runner** that runs any copy (baseline or branch) on the same cases and writes `results.json`
    to a given path; real-data results always under `~/.cache/<repo>-qa/`.
- Run and save the baseline. Draft the bar in `BAR.md` (e.g. no crashes, known failures fixed on real
  data, error metric under X, runtime not worse) and get the user's OK on it before the first fix, so
  the loop terminates on their terms.

## 2. Fix loop: one behavior per cycle

REQUIRED SUB-SKILLS: superpowers:systematic-debugging, then superpowers:test-driven-development
(red, green, refactor, commit), highest impact first, plus:

- Root cause from a minimal reproduction against the real tool. One variable per cycle; an unproven
  extra tweak waits until the bench can measure it.
- The red test asserts on output the user cares about (summary length, required sections), never on
  prompt or config text, with hand-derived expectations, never values computed by the code under test.
- Non-deterministic components (LLM, speech model): run the real model on scripted input, assert
  hand-derived thresholds, repeat to rule out variance; tag these slow tests so the default suite
  stays fast. Never mock the model itself; mock only side effects (uploads, notifications, storage).
- Code written before its test failed, including a fix against a test that passed immediately, is
  thrown away. The only test meant to pass as-is is a characterization test, added before
  refactoring untested code.
- Commit messages: what broke, why, evidence (numbers or synthetic stand-ins).
- Re-run the bench every few cycles; real-data numbers pick what's next. If several cycles don't move
  it toward the bar, stop and report the gap and options. Never lower the bar silently.
- Simplify as you go (dead code, duplicate paths, hard-coded paths, settings that silently do
  nothing), each behind a test. The `simplify` skill and `code-simplifier:code-simplifier` agent edit
  code: run them only to list candidates (tell them not to edit), then apply each yourself.

## 3. Agents for independent work

Per superpowers:dispatching-parallel-agents: give agents code and context, not your conclusions or
private data they don't need. Every brief states the live path and that the agent may not write
to or run anything there, the worktree to work in, and the isolated config, data and credentials.

- Review `git diff <snapshot tag>..HEAD` with `pr-review-toolkit:code-reviewer` and
  `pr-review-toolkit:silent-failure-hunter` (or superpowers:requesting-code-review), plus the
  `security-review` skill. Reproduce each finding as a red test, then fix; if it doesn't reproduce,
  say why and leave the code.
- Tuning sweeps on their own copies with ground truth, reporting a table and a recommendation.

## 4. Before declaring done

REQUIRED SUB-SKILL: superpowers:verification-before-completion.

- Re-run the worst historical case (the one current safeguards exist for). A regression there
  outweighs every other gain.
- Check every entry point (scripts, apps, schedulers) against new assumptions (locks, races, formats).
- Before/after table vs baseline on synthetic and real cases.
- Update CHANGELOG and config example if they exist; list the live install's migrations (config,
  dependencies, rebuilds).

## 5. Deploy: only with consent, when idle, reversibly

- **Consent:** invoking this skill, `/repo-qa-loop` included, is not deploy consent; neither is general
  trust ("I trust you", "ship it"). Deploy only after the user says yes having seen the bar result,
  migrations, pre-deploy commit and rollback command. If live tooling pushes, say the deploy is a
  push; that yes then covers the push too.
- **Only when `BAR.md` is met.** Otherwise report the misses and options. Only the user changes the
  bar, as a dated note under the original criteria.
- **Window by install type.** Periodic job: right after a run (durations from logs), or pause the
  scheduler if the gap is tighter than deploy plus tests. Always-on service: a
  low-traffic window; ask before restarting, health-check after. Auto-reloading folder (bind mount,
  watcher): the fast-forward is the deploy, so run suite and bench before it. Re-check locks and
  processes right before; never delete a lock or kill a job.
- **Fast-forward the live branch with the script**, from the live folder, after the user paused any
  auto-committer (its settings are often tracked files in the live folder):
  1. Before asking: `bash "$SK/scripts/deploy.sh" ~/.cache/<repo>-qa <qa-branch> --check` prints the
     pre-deploy commit, commits, files and rollback command, writing nothing. Show it in the consent
     request (if live tooling pushes, these commits reach the remote).
  2. Exit 3 (live branch moved): run the printed rebase in the worktree, re-run the suite, `--check`
     again. Any other refusal: stop and report it.
  3. After the yes, run it without `--check`, then the full suite from the live folder (isolated).
     Before an auto-committer resumes, `git status --porcelain --ignored` must match the pre-deploy
     listing, or test output gets committed and pushed.
- **Rollback:** `bash "$SK/scripts/rollback.sh" ~/.cache/<repo>-qa`. It keeps commits made after the deploy
  and refuses on conflicts, live folder untouched.
- Live DB schema or index changes need their own plan, yes and reverse migration.
- Live config changes get a dated backup (`<file>.bak-YYYY-MM-DD`), in the QA dir if the folder syncs.
- Pushing, PRs, re-processing historical data and external services need their own yes; offer them
  as next steps (never superpowers:finishing-a-development-branch's local-merge option on the live
  branch).
- Clean up worktrees and private scratch copies; keep the snapshot tag and QA branch.

## Rationalizations

| Thought | Reality |
|---|---|
| "The user said ship it / I trust you" | Not consent, not a met bar. Report misses; deploy only on an informed yes |
| "Just `--no-verify`, the hook fails on a file I didn't touch" | Save the patch, stop, ask |
| "Switching the live folder to a snapshot branch is harmless" | Auto-committers commit and push onto it. Tag instead |
| "The worktree run is isolated" | Only repo files are. Check config, data, locks, credentials; dry-run |
| "I'll write the test after the fix" | Throw the fix away; red test with hand-derived expectations first |

## Report

Plain language, short, no quotes from private data: what was wrong (evidence), what changed,
before/after numbers, what was deployed with the pre-deploy commit and rollback command, decisions
only the user can make, what's next.
