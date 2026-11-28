#!/usr/bin/env bash
# v0: literal copy of the SKILL.md rollback. Usage (in the live repo): rollback.sh QA_DIR [--revert]
QA="$1"
if [ "${2:-}" = --revert ]; then git revert --no-edit $(cat "$QA/deployed-ids")
else git reset -q --keep "$(cat "$QA/pre-deploy")"; fi
