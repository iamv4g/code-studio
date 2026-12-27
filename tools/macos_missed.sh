#!/bin/bash
# Prints `true` if no machine ever took the job `fonaco (macOS)` of this round, so
# that not one of its tests has run, and `false` otherwise. For the job
# `macos-missed` in .github/workflows/ci.yml.
#
# Usage: tools/macos_missed.sh OWNER/NAME RUN_ID RUN_ATTEMPT
#
# GitHub gives such a job up after 15 minutes. It then has the same result as one
# that a new push or its time limit has ended. Only the note tells them apart:
# what a machine has begun must never be tried again, or a test that hangs
# sometimes would pass.
set -euo pipefail

job=$(gh api "repos/$1/actions/runs/$2/attempts/$3/jobs?per_page=100" --jq '
  .jobs[] | select(.name == "fonaco (macOS)" and .conclusion == "cancelled"
    and (.runner_name // "") == "" and (.steps | length) == 0) | .id')
if [[ -z $job ]]; then
  echo false
  exit
fi
gh api "repos/$1/check-runs/$job/annotations" --jq '
  any(.[]; .message | contains("not acquired by Runner"))'
