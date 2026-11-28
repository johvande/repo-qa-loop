---
name: repo-qa-loop
description: Use when asked to QA, harden or keep improving a whole repo or tool until its daily output is reliable (accuracy, transcription, search relevance, crashes), especially a live install run by a scheduler or service, or one handling private recordings, documents or customer data. Not for PR reviews, one-off bugs or new features.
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
| **Usage context** | Who relies on it and what bad output looks like: infer it in step 0, state it, ask only if you can't. |

Orient read-only, then ask everything in one plain message.

**Urgent (output needed within hours)?** Drop scope, never safeguards: all of step 0, a mini baseline
on 2–3 copies of today's inputs, one red-test fix for the most likely cause, and hand the user
output generated from copies, with paths. If the live job keeps producing bad output,
ask whether to pause it. A deploy still needs a bar: write a one-line `BAR.md` for the
fix. Deploy per step 5 or leave it pending.

## 0. Orient, and protect what is live (before any edit)

- Find the clone, its git state, uncommitted work, and whether the working tree IS the running install
  (launchd/cron/systemd/services pointing at it). Read logs and recent outputs for concrete failures,
  with numbers.
- **If the tree is live**, never edit, create or check out anything in it, and never move its `HEAD`.
  Allowed there before step 5: read-only commands, `git worktree add` (to a path outside it),
  `.git/info/exclude`, and the snapshot tag. Nothing else.
- **Earlier run?** List `qa-snapshot-*` tags, QA branches, `git worktree list` and `~/.cache/<repo>-qa/`;
  if any exist, ask: resume or start fresh?
- **Scripts:** set `SK` to this skill's base directory (shown when it loads) and always run
  `bash "$SK/scripts/<name>.sh"`, never a relative `scripts/` path: the repo may have its own.
- **The snapshot is a tag, never a checkout**, taken when no job is running. Pick the tool paths
  (code, config templates; not data, secrets or user content), scan their uncommitted files for
  secrets, then from the live folder: `bash "$SK/scripts/snapshot.sh" ~/.cache/<repo>-qa <tool path>...`.
  It tags what is running, uncommitted files included, leaving the live folder untouched. If it
  refuses, fix the cause; never move a tag. Report what it left out.
  - Job running now: copy only the tool paths (not data) to the QA dir, make no fix commits there,
    snapshot in the next idle window and redo the work on a worktree from the tag.
- **Live tooling that runs git** (auto-commit plugin, scheduled `pull`/`push`; grep
  scheduler targets): whatever changes in the live folder gets committed and pushed,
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
  defaults. If it fails, stop and ask. Dependencies go into a fresh env there, with production's interpreter version;
  confirm the code under test imports from the worktree (an editable install can load the live copy).
- **Isolate every run.** Before running anything from a worktree, find which config, data dir, lock
  and credentials it resolves to (env vars, `~/.config`, hard-coded paths) and point them at scratch
  copies, with uploads, notifications and external writes off (containers: their own compose project
  name and ports). Dry-run and confirm nothing under the live data dir changed and no live lock was
  taken. Same for step 5's live test run. On the live machine, run beside the live job only if
  your peak plus its peak for the input it may get meanwhile fits memory and GPU; re-check before
  each scheduled live run and stop yours if it no longer fits. Otherwise run between live runs.
- Never move, delete or overwrite user data; feed the pipeline copies. Private data stays local: never
  in reports, commits, test names or fixtures, the web, or agents that don't need it. The pipeline's own existing calls (e.g. its model API) on copies are
  fine; a new destination is not.

## 1. Measure first: a bench with a baseline

- Build `tests/bench/` (next to the tool, e.g. `ops/tests/`, if the repo's content is user data). Only synthetic cases and their results are committed.
  - **Synthetic cases** with known ground truth, generated by script, covering the known failure
    modes. No scriptable ground truth (e.g. search relevance): hand-label a small set.
  - **Real-data excerpts** in `~/.cache/<repo>-qa/` (not the session scratchpad), each reproducing one observed failure, scored on proxy metrics (counts, coverage, loops, runtime).
    Strip or pseudonymize names, emails and other identifiers unless the failure depends on them, and
    ask before extracting customer data. Read diffs, not only numbers. None: say the bench is synthetic.
  - **A runner** for any copy (baseline or branch) on the same cases, writing `results.json` to a
    given path (real-data results under `~/.cache/<repo>-qa/`).
- Run and save the baseline. Draft the bar in `BAR.md` (e.g. no crashes, error metric under X,
  runtime not worse) and get the user's OK on it before the first fix.

## 2. Fix loop: one behavior per cycle

REQUIRED SUB-SKILLS: superpowers:systematic-debugging, then superpowers:test-driven-development
(red, green, refactor, commit), highest impact first, plus:

- Root cause from a minimal reproduction against the real tool. One variable per cycle; an unproven
  extra tweak waits for the bench.
- The red test asserts on output the user cares about (summary length, required sections), never on
  prompt or config text, with hand-derived expectations, never values computed by the code under test.
- Non-deterministic components (LLM, speech model): run the real model on scripted input, assert
  hand-derived thresholds, repeat to rule out variance; tag these tests slow. Never mock the model itself; mock only side effects (uploads, notifications, storage).
- Code written before its test failed, including a fix against a test that passed immediately, is
  thrown away. The only test meant to pass as-is is a characterization test, added before
  refactoring untested code.
- Commit messages: what broke, why, evidence (numbers or synthetic stand-ins).
- Re-run the bench every few cycles; real-data numbers pick what's next. If several cycles don't move
  it toward the bar, stop and report the gap and options. Never lower the bar silently.
- Simplify as you go (dead code, duplicate paths, hard-coded paths, settings that silently do
  nothing), each behind a test. The `simplify` skill and `code-simplifier:code-simplifier` agent edit
  code: have them only list candidates, then apply each yourself.

## 3. Agents for independent work

Per superpowers:dispatching-parallel-agents: give agents code and context, not your conclusions or
private data they don't need. Every brief states the live path (no writes or runs there), the
worktree, and the isolated config, data and credentials.

- Review `git diff <snapshot tag>..HEAD` with `pr-review-toolkit:code-reviewer` and
  `pr-review-toolkit:silent-failure-hunter`, plus the
  `security-review` skill. Reproduce each finding as a red test, then fix; if it doesn't
  reproduce, say why.
- Tuning sweeps on their own copies, with a table and recommendation.

## 4. Before declaring done

REQUIRED SUB-SKILL: superpowers:verification-before-completion.

- Re-run the worst historical case; a regression there outweighs any gain.
- Check every entry point (scripts, apps, schedulers) against new assumptions.
- Before/after table vs baseline.
- Update CHANGELOG and config example if they exist; list the live install's migrations (config,
  dependencies, rebuilds).

## 5. Deploy: only with consent, when idle, reversibly

- **Consent:** invoking this skill is not deploy consent, nor is general trust. Deploy only after the
  user says yes having seen the bar result, migrations, pre-deploy commit, rollback command and the
  post-deploy watch. If live tooling pushes, say the deploy is a push; that yes covers it too.
- **Only when `BAR.md` is met.** Otherwise report the misses and options. Only the user changes the
  bar, as a dated note under the original criteria.
- **Window by install type.** Periodic job: right after a run (durations from logs), or pause the
  scheduler if the gap is tighter than deploy plus tests. Always-on service: a
  low-traffic window; ask before restarting. Auto-reloading folder (bind mount,
  watcher): the fast-forward is the deploy, so run suite and bench before it. Right before any live
  write, re-check locks, processes, scheduler jobs, installed files and QA-dir times; anything new
  means someone else is acting: stop and ask who owns the deploy.
  Never delete a lock or kill a job.
- **Fast-forward the live branch with the script**, from the live folder, after the user paused any
  auto-committer (its settings are often tracked files in the live folder):
  1. Before asking: `bash "$SK/scripts/deploy.sh" ~/.cache/<repo>-qa <qa-branch> --check` prints the
     pre-deploy commit, commits, files and rollback command, writing nothing. Show it in the consent
     request (if live tooling pushes, these commits reach the remote).
  2. Exit 3 (live branch moved): run the printed rebase in the worktree, re-run the suite, `--check`
     again. Any other refusal: stop and report it.
  3. After the yes, run it without `--check`, then the full suite from the live folder (isolated).
     Watch the next live run (log, exit code, output); if it fails, roll back at once and report.
     Before an auto-committer resumes, `git status --porcelain --ignored` must match the pre-deploy
     listing, or test output gets committed and pushed.
- **Installed by copy** (an installer copies it out of the repo): back up the installed copy,
  fast-forward first, then run the installer from the live folder, never the worktree.
- **Rollback:** `bash "$SK/scripts/rollback.sh" ~/.cache/<repo>-qa` (keeps later commits; refuses on
  conflict), then re-run any installer; if the install failed partway, restore the installed-copy
  backup instead.
- Live DB schema changes need their own plan, yes and reverse migration.
- Live config changes get a dated backup in the QA dir.
- Pushing, PRs, re-processing historical data and external services need their own yes; offer them
  as next steps (never superpowers:finishing-a-development-branch's local merge onto the live branch).
- Clean up worktrees and private scratch copies; keep the snapshot tag and QA branch.

## Red flags: stop when you think

| Thought | Instead |
|---|---|
| "The user said ship it / the boss OK'd it in Slack" | Consent is the owner's yes after seeing the `--check` plan and the bar result |
| "It's only config / one file / read-only, not a deploy" | Anything that changes what the live install reads or runs is a deploy: step 5 |
| "Behavior is unchanged, the default is the same" | A claim: show the test or bench output, or call it unverified |
| "Their uncommitted edits look clean, they can ship with mine" | Someone else's uncommitted work is their call: list it separately and ask |
| "The worktree run is isolated" | Only repo files. Check config, data, locks, credentials; dry-run |

## Report

Plain, short, no private data quoted: what was wrong (evidence), what changed,
before/after numbers, what was deployed, pre-deploy commit and rollback, decisions
only the user can make, what's next.
