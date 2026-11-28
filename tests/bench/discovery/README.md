# Discovery test

Checks that the frontmatter description picks this skill for the right requests and not for near-misses.
Give a fresh agent `skills-*.md` (the competing skills plus this one) and `requests.md` + `requests-hard.md`,
3 runs per description. Expected repo-qa-loop picks: 1 3 6 8 10 and hard H1 H4 H6 H7 H10; nothing else.

2026-11-28: old description (439 chars) 22/22 x3; new (327 chars) 22/22 x3 (H8 none/simplify, both acceptable).
