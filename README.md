# repo-qa-loop

A Claude Code skill for QA-ing and hardening a whole repo or tool toward one quality goal
(accuracy, transcription fidelity, search relevance, reliability) until it is good enough for daily use.

It is built for the risky case: the working tree is a live install run by launchd, cron or systemd,
or the pipeline processes private recordings, documents or customer data.

What it makes the agent do:

1. Protect the live install: snapshot as a tag (the live folder never changes branch), all edits in a
   git worktree outside it, every run isolated.
2. Measure first: a bench with synthetic and real-data cases, a saved baseline, and a written bar in `BAR.md`.
3. Fix test-first, one behavior per cycle, committed with evidence.
4. Use agents for independent review and tuning.
5. Verify, then deploy only after an informed yes, in an idle window, with a rollback command.

The git steps that touch a live repo (snapshot, deploy, rollback, saving a patch when a hook blocks a
commit) are bundled scripts in `skills/repo-qa-loop/scripts/`. They run every check before the first
write and refuse rather than lose live work.

## Install

```bash
git clone https://github.com/johvande/repo-qa-loop.git
mkdir -p ~/.claude/skills
cp -r repo-qa-loop/skills/repo-qa-loop ~/.claude/skills/
```

Then in Claude Code:

```
/repo-qa-loop <repo path or GitHub name> "<quality goal>" [usage context]
```

## Tests

`tests/bench/` is the skill's own bench:

- `bash tests/bench/recipes.sh` runs the scripts in throwaway repos (41 cases: dirty and moving live
  branches, auto-committers, ignored files, renames, locks, user git config, hooks).
- `scenarios/` and `rubrics/` are pressure scenarios for agents following the skill, graded blind;
  see `RUN.md` and `BAR.md`.

## Works best with

The skill links to these if installed:
[superpowers](https://github.com/obra/superpowers) (`systematic-debugging`,
`test-driven-development`, `dispatching-parallel-agents`, `requesting-code-review`,
`verification-before-completion`, `finishing-a-development-branch`), the `pr-review-toolkit`
agents, and the `simplify` and `security-review` skills.

## License

MIT
