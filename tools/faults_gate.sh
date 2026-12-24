#!/bin/bash
# Fails unless the fault jobs of a pull request tried each planned fault once and
# passed. For the job `gates` in .github/workflows/ci.yml.
#
# Usage: PLAN=RESULT FAULTS=RESULT tools/faults_gate.sh DIRECTORY
#
# PLAN and FAULTS are the results of the jobs `fault-plan` and `faults`. The
# directory has `planned.txt` and a `tried-N.txt` from each fault job, written by
# `tools/mutate.dart --record`.
#
# GitHub skips the fault jobs when the plan has no faults, but also when the plan
# failed, and takes a skipped job for a passed one. So a skipped job only counts
# as passed when the plan succeeded and its list is there and empty.
set -euo pipefail
export LC_ALL=C

echo "fault plan: ${PLAN:-none}, faults: ${FAULTS:-none}"
planned=$1/planned.txt
if [[ ${PLAN:-} != success || ! -f $planned ]]; then
  echo 'There is no plan of the faults.' >&2
  exit 1
fi

expected=success
if [[ ! -s $planned ]]; then expected=skipped; fi
if [[ ${FAULTS:-} != "$expected" ]]; then
  echo "The result of the fault jobs must be $expected." >&2
  exit 1
fi

tried=$(mktemp)
trap 'rm -f "$tried"' EXIT
find "$1" -name 'tried-*.txt' -exec cat {} + | sort > "$tried"
if ! diff <(sort "$planned") "$tried"; then
  echo 'Lines with < were planned and not tried, with > tried and not planned.' >&2
  exit 1
fi
echo "Tried all $(wc -l < "$planned" | tr -d ' ') faults of the plan, each once."
