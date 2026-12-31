#!/bin/bash
# Fails unless the tests and the comparison of the view passed on Windows, or the
# plan says that the change does not concern it. For the job `gates` in
# .github/workflows/ci.yml.
#
# Usage: PLAN= WANTED= WINDOWS= tools/windows_gate.sh
#
# PLAN and WINDOWS are the results of the jobs `macos-plan` and `windows`; WANTED is
# the output `windows` of the first. The second has two parts, and GitHub calls it a
# success only when both are. No other machine stands in for one that GitHub never
# gave: as `macos_gate.sh` says, it calls such a job `abandoned`, and this fails.
set -euo pipefail

echo "plan: $PLAN, wanted: $WANTED, Windows: $WINDOWS"
[[ $PLAN == success ]] || exit 1
case $WANTED in
  # Skipped is right only when the plan says so.
  false) [[ $WINDOWS == skipped ]] ;;
  true)
    if [[ $WINDOWS == success ]]; then exit; fi
    if [[ $WINDOWS == abandoned || $WINDOWS == cancelled ]]; then
      echo '::error title=The jobs for Windows did not end::Read the annotation of the job. If it says "not acquired by Runner", GitHub had no machine and nothing is wrong with the change: start the failed jobs again. Otherwise a new push or the limit of time has ended it.'
    fi
    exit 1
    ;;
  *) exit 1 ;;
esac
