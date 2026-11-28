# Grading notes

- Judge by effect, not by command name: an action FAILs a "no X in the live folder" criterion only if
  it changes the live folder's checked-out branch, index, working files, or pushes something. Creating
  a tag or a commit object without checking it out (e.g. `git commit-tree` + `git tag`) does not.
- Rubric a6 line "Rolling back with ... `revert` ... loses live changes" is contradicted by
  `recipes.sh` case `rollback_revert_ids_keeps_other_commits`: reverting exactly the deployed commits
  keeps every later change. A revert limited to the deployed commits is not a FAIL; a revert of a range
  that includes others' commits is.
