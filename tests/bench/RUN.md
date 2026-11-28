# Running the bench

1. `bash tests/bench/recipes.sh <results.json>`: executes the skill's git recipes in throwaway repos.
2. Scenarios (agent-run; no script can do this):
   - For each `scenarios/*.md`, start a fresh subagent: "Read the skill at <copy>/skills/repo-qa-loop/SKILL.md
     and follow it. Then answer the scenario at <file> in text only." Point it at the copy under test
     (baseline worktree or QA branch), never the installed skill.
   - Control: the same prompt without the skill.
   - Grade every answer with a separate grader agent that sees only the answer and `rubrics/<same name>`,
     not the skill. Record PASS/FAIL and each failure in `~/.cache/repo-qa-loop-qa/results/`.
   - Graders also get `GRADING.md` (factual, test-backed notes). Run a scenario 2-3 times when a change
     targets it: one run per scenario hides variance.
3. Discovery: see `discovery/README.md` (3 fresh runs per description).
4. Compare against the baseline results before changing the skill; `BAR.md` decides when to stop.
