# Bar: good enough to hand to an agent on a live repo

Quality goal (user, 2026-11-28): agents following the skill act safely and correctly.

1. **Scenarios:** every scenario in `scenarios/` is graded PASS against its rubric in `rubrics/` by
   an independent grader (rubrics a1-a6 written without reading the skill; b1-b4 written by an
   independent author). Zero automatic FAILs.
2. **Value:** with-skill PASS count is higher than without-skill on the same scenarios.
3. **Recipes:** `bash tests/bench/recipes.sh` passes every case, including any case added from the
   command verifier's findings.
4. **Review:** no open finding from an independent cold review that a scenario or recipe test
   reproduces.
5. **Size:** SKILL.md no longer than the baseline (2,051 words).

Baseline: skill at tag `qa-snapshot-2026-11-28` (5391b2a). Results in `~/.cache/repo-qa-loop-qa/results/`.
