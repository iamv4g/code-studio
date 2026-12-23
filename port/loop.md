# Unattended port loop

One iteration ports one group of units and merges it. Read `AGENTS.md` first and follow "Start of a session". The stages are those of `stages.json`; `STATUS.md` lists the next units.

## Order

1. `common/core` and the parts of `src/vs/base/common` it needs.
2. Piece tree (`common/model/pieceTreeTextBuffer`).
3. Text model and undo (`common/model`).
4. Cursor (`common/cursor`), with word and type operations.
5. View model and view layout (`common/viewModel`, `common/viewLayout`), as far as a first view needs them.
6. First `fonaco`: painting, scrolling, caret, selection, mouse, text input and a simple copy and paste. Build the view and performance gates first. Add the macOS job to CI.
7. Stage 6b: the other view parts, the services for features and the support for screen readers. See `notes/view.md`.
8. The rest of `common/`, then `contrib/` one contribution at a time. The diff editors and the minimap come here.

## One iteration

1. Start from a clean, fresh `main`. If a pull request of an earlier iteration is open, see "While the review and CI run".
2. Choose the next units in the order above whose dependencies are ported. A group has 1500 to 2000 lines of upstream code, because review, CI and merge take about the same time for any size. Take less for code that is hard to get right, such as the piece tree: one file there is a group. Take less also when the units have nothing to do with each other.
3. Follow `port-module`, then `verify-module` by the agent `port-reviewer`, then `ship-change`. For more than 1000 lines start two reviewers at the same time, each with its own units, so that a larger group is not read less closely.
4. While the review and CI run, start the next iteration as described below.

A row of `src/vs/base` or `src/vs/platform` is added to `units.tsv` when its port starts. Port only what a unit needs.

## While the review and CI run

The time until the merge can go into the next group. Work one group ahead at most, and never have two port pull requests of one session open: every group changes the same files of the ledger, and `main` accepts only a branch that is up to date. Below, `<open>` is the branch in review or in CI and `<next>` the one after it.

1. Run `dart run tools/check.dart` and `dart run parity/bin/parity.dart` for `<open>` and commit it, then start its review. Run `dart run tools/mutate.dart --changed=origin/main` beside the review, not before it. It reads the working directory while it runs, so run it in a copy like that of the reviewers, with the files of `parity/build`, or do not switch branches under it. Be done with its survivors before the pull request opens: a fault that only CI finds costs another round of CI.
2. Give the reviewers a copy of their own, because the working directory moves on:

   ```sh
   git worktree add --detach <copy> <open>
   ln -s "$PWD/upstream" <copy>/upstream
   ln -s "$PWD/parity/node_modules" <copy>/parity/node_modules
   (cd <copy> && flutter pub get --enforce-lockfile)
   ```

   `<copy>` is a new path in the scratch directory. Tell the reviewers to work there and to change nothing. Afterwards remove the two links first, then the copy with `git worktree remove <copy>`.
3. Create the next branch with `git switch -c <next> <open>`. Read upstream, write the port and its tests, and commit there. Do not open its pull request yet.
4. When the review reports, or CI fails, commit what is there and go back to `<open>`. Fix the findings, run the gates again, and push. Then `git rebase <open> <next>`.
5. Open the pull request of `<open>` only when no finding is open. Wait for CI in the background.
6. When CI is green, note the last commit of `<open>` that the next branch contains (`git merge-base <open> <next>`), then merge. The squash gives the merged commits a new identity, so move only the new ones: `git fetch`, then `git rebase --onto origin/main <noted commit> <next>`.
7. In a conflict in the ledger or the notes, keep the rows and texts of both sides. Generated files are not merged by hand: run `dart run tools/sync_ledger.dart`, `dart run tools/scan_interfaces.dart` and `dart run tools/status.dart` again.
8. Run `check.dart` and `parity.dart` on the rebased branch, also when they passed before. Only then does it become `<open>` and go into review.
9. After a rebase or a small fix of a branch whose faults were tried before, push as soon as `check.dart` and `parity.dart` pass. CI tries the faults again, so do not wait for a run on the machine. For a fix of ported code, try its file alone beside CI. The owner agreed to this on 2026-12-23.

## Under a coordinator

Several sessions can port at the same time when a session named `Coordinator` divides the work, see `coordinator.md`. A session that it started, or that it gave work to, differs in these points:

- Work in your own worktree, never in the directory of another session. Before the first gate, link `upstream` and `parity/node_modules` to those of the main directory as shown above and run `flutter pub get --enforce-lockfile`. Do not commit the links.
- Port only the units you were given. If you need another one, ask for it.
- Send every question to `Coordinator` by message, at once, also one that the owner must answer. Never wait for an answer in your own window, where nobody reads it. Say what you need, the choices and what you recommend, and go on with work that does not depend on the answer.
- When CI is green, send the number of the pull request to `Coordinator` and do not merge. Rebase when it asks for it.
- Report also when the assigned work is finished, when a unit becomes `partial`, and when a gate on `main` fails.

## When something does not work

- After three different attempts at one unit, set it to `partial`, write what was tried and the evidence into its area's notes, open an issue labeled `blocked`, and take other work.
- A flaky check is a bug to fix, not a reason to run it again until it passes.
- Never hold back a failure: the row, the pull request and the report say the same.

## When to ask the owner

Only when all remaining work is blocked, or for a change of scope, architecture, a gate's limit or the branch protection. Under a coordinator, ask through it. Real Telex input needs a recording by the owner; use simulated input until then, and keep the row `partial`.

## Done

Every row is `verified`, or `skip` with a reason, and all gates pass on `main`.
