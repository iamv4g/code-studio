#!/bin/bash
# Fails unless the tests of `fonaco` passed on macOS, or the plan says that the
# change does not concern it. For the job `gates` in .github/workflows/ci.yml.
#
# Usage: PLAN= WANTED= MACOS= MISSED_JOB= MISSED= INTEL= tools/macos_gate.sh
#
# PLAN, MACOS, MISSED_JOB and INTEL are the results of the jobs `macos-plan`,
# `fonaco-macos`, `macos-missed` and `fonaco-macos-intel`; WANTED and MISSED are the
# outputs of the first and the third. The tests on Intel count only when no
# machine ever took the job before them. GitHub calls such a job `abandoned` in
# `needs`, though its API says `cancelled`.
set -euo pipefail

has_not_ended() { [[ $1 == abandoned || $1 == cancelled ]]; }

echo "plan: $PLAN, wanted: $WANTED, macOS: $MACOS, missed: $MISSED ($MISSED_JOB), Intel: $INTEL"
[[ $PLAN == success ]] || exit 1
case $WANTED in
  # Skipped is right only when the plan says so.
  false) [[ $MACOS == skipped ]] ;;
  true)
    if [[ $MACOS == success ]]; then exit; fi
    if has_not_ended "$MACOS" && [[ $MISSED_JOB == success && $MISSED == true ]]; then
      if [[ $INTEL == success ]]; then exit; fi
      if has_not_ended "$INTEL"; then
        echo '::error title=No machine with macOS::GitHub had none for the tests, and the second try on Intel did not end either. Read its annotation. If it says "not acquired by Runner", nothing is wrong with the change: start the failed jobs again.'
      fi
    fi
    exit 1
    ;;
  *) exit 1 ;;
esac
