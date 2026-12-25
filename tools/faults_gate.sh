#!/bin/bash
# Fails unless each planned fault was tried once now, with success, or caught in
# an earlier round of the pull request. For the job `gates` in .github/workflows/ci.yml.
#
# Usage: PLAN=RESULT FAULTS=RESULT tools/faults_gate.sh DIRECTORY
#
# PLAN and FAULTS are the results of the jobs `fault-plan` and `faults`. The
# directory has `planned.txt` and a `tried-N.txt` from each fault job, written by
# `tools/mutate.dart --record`. If the plan left faults out, they are in
# `caught/caught-earlier.tsv`, with what caught them and in which round.
#
# GitHub skips the fault jobs when there are no faults to try, but also when the plan
# failed, and takes a skipped job for a passed one. So a skipped job only counts
# as passed when the plan succeeded, its list is there and all of it was caught
# before.
set -euo pipefail
export LC_ALL=C

echo "fault plan: ${PLAN:-none}, faults: ${FAULTS:-none}"
planned=$1/planned.txt
if [[ ${PLAN:-} != success || ! -f $planned ]]; then
  echo 'There is no plan of the faults.' >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
earlier=$1/caught/caught-earlier.tsv
if [[ ! -f $earlier ]]; then earlier=/dev/null; fi
cut -f 1,2 "$earlier" | sort > "$work/earlier"
sort "$planned" > "$work/planned"

expected=success
if diff -q "$work/planned" "$work/earlier" > /dev/null; then expected=skipped; fi
if [[ ${FAULTS:-} != "$expected" ]]; then
  echo "The result of the fault jobs must be $expected." >&2
  exit 1
fi

find "$1" -name 'tried-*.txt' -exec cat {} + | sort > "$work/tried"
if ! diff "$work/planned" <(sort "$work/tried" "$work/earlier"); then
  echo 'Lines with < were planned and neither tried nor caught before, with >' \
    'not planned or there twice.' >&2
  exit 1
fi
count() { wc -l < "$1" | tr -d ' '; }
echo "$(count "$work/planned") faults planned: $(count "$work/tried") tried now," \
  "$(count "$work/earlier") caught before."
cut -f 5 "$earlier" | sort | uniq -c | sed 's/^ *\([0-9]*\) /  \1 in round /'
