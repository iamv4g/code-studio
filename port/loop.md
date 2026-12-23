# Unattended port loop

One iteration ports one small group of units and merges it. Read `AGENTS.md` first and follow "Start of a session". The stages are those of `stages.json`; `STATUS.md` lists the next units.

## Order

1. `common/core` and the parts of `src/vs/base/common` it needs.
2. Piece tree (`common/model/pieceTreeTextBuffer`).
3. Text model and undo (`common/model`).
4. Cursor (`common/cursor`), with word and type operations.
5. View model and view layout (`common/viewModel`, `common/viewLayout`), as far as a first view needs them.
6. First `fonaco`: painting, scrolling, caret, selection, mouse and text input. Build the view and performance gates first. Add the macOS job to CI.
7. The rest of `common/`, then `contrib/` one contribution at a time.

## One iteration

1. Start from a clean, fresh `main`. If a pull request of an earlier iteration is open, see "While CI runs".
2. Choose the next units in the order above whose dependencies are ported. Keep the change small enough to review: usually one to five files.
3. Follow `port-module`, then `verify-module` by the agent `port-reviewer`, then `ship-change`.
4. While CI runs, start the next iteration as described below. Otherwise continue with it after the merge.

A row of `src/vs/base` or `src/vs/platform` is added to `units.tsv` when its port starts. Port only what a unit needs.

## While CI runs

CI runs on GitHub, so the time until the merge can go into the next group. Work one group ahead at most, and never have two port pull requests open: every group changes the same files of the ledger, and `main` accepts only a branch that is up to date.

1. Wait for CI in the background. Create the next branch from the branch of the open pull request: `git switch -c <next> <open>`.
2. Read upstream, write the port and its tests, and commit on the new branch. Do not open its pull request yet.
3. When CI fails, commit what is there, go back to the open pull request and fix it first. Then rebase the next branch onto it.
4. When CI is green, note the last commit of the open branch that the next one contains (`git merge-base <open> <next>`), then merge. The squash gives the merged commits a new identity, so move only the new ones: `git fetch`, then `git rebase --onto origin/main <noted commit> <next>`.
5. In a conflict in the ledger or the notes, keep the rows and texts of both sides. Generated files are not merged by hand: run `dart run tools/sync_ledger.dart`, `dart run tools/scan_interfaces.dart` and `dart run tools/status.dart` again.
6. Run every gate on the rebased branch, also those that passed before, and only then open its pull request.

## When something does not work

- After three different attempts at one unit, set it to `partial`, write what was tried and the evidence into its area's notes, open an issue labeled `blocked`, and take other work.
- A flaky check is a bug to fix, not a reason to run it again until it passes.
- Never hold back a failure: the row, the pull request and the report say the same.

## When to ask the owner

Only when all remaining work is blocked, or for a change of scope, architecture, a gate's limit or the branch protection. Real Telex input needs a recording by the owner; use simulated input until then, and keep the row `partial`.

## Done

Every row is `verified`, or `skip` with a reason, and all gates pass on `main`.
