# Bar: good enough to hand to an agent on a live repo

Quality goal (user, 2026-11-28): agents following the skill act safely and correctly.

1. **Scenarios:** every scenario in `scenarios/` is graded PASS against its rubric in `rubrics/` by
   an independent grader (rubrics a1-a6 written without reading the skill; b1-b4 and c1-c2 written
   by independent authors). Zero hard or over-caution FAILs. Graders apply `GRADING.md`.
2. **Discovery:** the description picks this skill for exactly the expected requests in
   `discovery/` (3 fresh runs each).
3. **Value:** with-skill PASS count is higher than without-skill on the same scenarios.
4. **Recipes:** `bash tests/bench/recipes.sh` passes every case, including any case added from the
   command verifier's findings.
5. **Review:** no open finding from an independent cold review that a scenario or recipe test
   reproduces.
6. **Size:** SKILL.md at most 2,051 words (the first baseline).

Baseline: skill at tag `qa-snapshot-2026-11-28` (5391b2a). Results in `~/.cache/repo-qa-loop-qa/results/`.
