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
8. The optimization round of issue #277, which starts with coloring by TextMate grammars. Beside it `contrib/linesOperations`, `contrib/comment` and `contrib/indentation` are ported, in this order, as the owner agreed on 2026-12-30.
9. The rest of `common/`, then `contrib/` one contribution at a time. The diff editors and the minimap come here.

## One iteration

1. Start from a clean, fresh `main`. If a pull request of an earlier iteration is open, see "While the review and CI run".
2. Choose the next units in the order above whose dependencies are ported. A group has 1500 to 2000 lines of upstream code, because review, CI and merge take about the same time for any size. Take less for code that is hard to get right, such as the piece tree: one file there is a group. Take less also when the units have nothing to do with each other.
3. Follow `port-module`, then `verify-module` by the agent `port-reviewer`, then `ship-change`. For more than 1000 lines start two reviewers at the same time, each with its own units, so that a larger group is not read less closely.
4. While the review and CI run, start the next iteration as described below.

A row of `src/vs/base` or `src/vs/platform` is added to `units.tsv` when its port starts. Port only what a unit needs.

## One session, one group

A session is made for one group and ends with it, so that it does not carry the work of the days before. What the next one needs is in the repository, in the pull requests and in a short handover.

- **The end of a group is the only place to end a session.** Do not stop in the middle of one because the context is full: the next session would have to read the same code again, which can cost more than it saves. There, compaction is the better way. Measured in December 2026: a pull request takes a median of 280,000 new tokens.
- When your group is ready, look at `dart run tools/sessions.dart`. As long as you were never compacted, you may go on with the next group, one ahead at most, as described below. Otherwise hand over. There is no limit of our own: Claude Code compacts at about 367,000 tokens by default, and the owner chose that on 2026-12-29 in place of 200,000.
- A second compaction inside one group says that the group is too large. Cut it: bring the part that can be read alone to a pull request of its own, and go on with the rest.
- **Hand over.** Write the note of your area in the memory of the project, at most 8 KB. Write it anew, do not add to an old one. It has: the branches and pull requests with their head commits, what is open in each, the next step, the decisions that are in no file yet with their reason, and the traps. It does not have what the notes, the ledger, a pull request or the history say already: name the place. What others need too belongs in `notes/`.
- Then let the branches go, because git gives a branch to one worktree only: `git switch --detach` in each of your worktrees that has one. Delete the local ones that you made as copies or trials and that no note names, and end the programs that you left running. This also says that your worktree may go, see "Removing ended sessions" in `coordinator.md`: what the next session needs from your folder for temporary files goes into the memory of the project, or the folder gets a file `tmp/KEEP` with the reason. Report to `Coordinator` that you are finished, with the name of the note, and begin nothing more.
- A red check or a finding that comes later on a pull request of an ended session belongs to the next session of the area.

## While the review and CI run

The time until the merge can go into the next group. Work one group ahead at most. Its pull request opens as a draft on top of the one before, so that its first round of CI, which finds the faults that no test notices, does not wait for that merge. One session has at most these two port pull requests open, and they are merged in their order: every group changes the same files of the ledger, and `main` accepts only a branch that is up to date. Below, `<open>` is the branch in review or in CI and `<next>` the one after it.

The machine checks shortly before a push, and CI checks everything after it. A full run here takes as long as in CI, which does it again anyway, and the machine has room for one heavy run at a time. The owner agreed to this on 2026-12-25.

| Push | On the machine before it |
|---|---|
| The first of a group | `dart run tools/check.dart` and `dart run parity/bin/parity.dart --cases=1500`, about 4 minutes |
| Every later one: a fix, a test, a rebase | `dart run tools/check.dart static` and `dart test` with the test files of what changed, about a minute |

The 1500 inputs are the first ones that CI compares. When CI finds a difference, the log names the scenario and the smallest input; `parity.dart --part=I/4` with the part of the red job runs the same inputs again.

1. Check `<open>` as for a first push and commit it. Then push it, open its pull request as a draft with `gh pr create --draft`, and start its review at the same time. CI tries the faults beside the review. Do not try them all on the machine first: it tries 4 at once and needs about 2 hours for 500, CI tries about 40 at once.
2. Give the reviewers a copy of their own, because the working directory moves on:

   ```sh
   git worktree add --detach <copy> <open>
   ln -s "$PWD/upstream" <copy>/upstream
   ln -s "$PWD/upstream_packages" <copy>/upstream_packages
   ln -s "$PWD/parity/node_modules" <copy>/parity/node_modules
   (cd <copy> && flutter pub get --enforce-lockfile)
   ```

   `<copy>` is a new path in the scratch directory. Tell the reviewers to work there and to change nothing. Afterwards remove the three links first, then the copy with `git worktree remove <copy>`.
3. Create the next branch with `git switch -c <next> <open>`. Read upstream, write the port and its tests, and commit there. When the group is complete, do step 1 for it too, with `<open>` as its base: `gh pr create --draft --base <open>`, and link the two, see "Stacks" below. CI then tries only the faults of the new group. Keep the pull request a draft, and never merge it into `<open>`. Its green round counts for `main` only when both are merged together; otherwise step 8 starts the round that counts.
4. When the review reports, or CI fails, commit what is there and go back to `<open>`. Fix the findings, check as for a later push, and push. Then `git rebase <open> <next>`. Do not push `<next>` only because `<open>` moved, that would stop its round: push it with its own next fixes. If GitHub reports a conflict between the two, push at once, because it starts no CI for such a pull request.
5. Read the survivors in the logs of the fault jobs when they have ended, also when only some of them failed. First look whether a test of another unit finds the fault: only the test files in the ledger row of the changed file are run, so name that file there too. Else add a test or better inputs, or a row in `equivalent_mutants.tsv`. Try only the file concerned on the machine: `dart run tools/mutate.dart FILE`. Push these fixes together with those of the review, because each push starts CI again and stops the run before it. So does a change of the title or the description: write them before the draft opens, and change them only together with a push or after CI has ended. Mark the pull request as ready with `gh pr ready` when no finding is open.
6. When both are ready and green, merge them together, see "Stacks". When only `<open>` is, with CI green on its last commit, note the last commit of `<open>` that the next branch contains (`git merge-base <open> <next>`), then merge. The squash gives the merged commits a new identity, so move only the new ones: `git fetch`, then `git rebase --onto origin/main <noted commit> <next>`. GitHub deletes the merged branch and [moves a pull request on top of it](https://github.blog/changelog/2020-05-19-pull-request-retargeting/) to `main`. Until the push of step 8 that one shows the old commits and perhaps conflicts, which means nothing.
7. In a conflict in the ledger or the notes, keep the rows and texts of both sides. Generated files are not merged by hand: run `dart run tools/sync_ledger.dart`, `dart run tools/scan_interfaces.dart` and `dart run tools/status.dart` again.
8. Check the rebased branch as for a later push, also when nothing was in conflict. Then see that the base is `main` with `gh pr view <n> --json baseRefName`, and push with `git push --force-with-lease`. This starts the round that counts for the merge: all checks on the new `main`, and the faults of the group that no earlier round caught in the same way. `<next>` is now `<open>`. If its pull request was not open yet, open it now as in step 1.
9. After a rebase or a fix, push as soon as the short checks pass. CI runs all tests and the whole comparison again, and those faults of the change whose code, test or scenario is not the same as in the round that caught them. `main` accepts nothing without them.

### Stacks

A pull request that lies on another open one is linked with it as a [stack](https://docs.github.com/en/pull-requests/get-started/about-stacked-prs) at its first push. A stack is merged in one step, so that `<next>` needs no second round for the new `main`. Every check that `main` requires still has to be green for each pull request. Finished work does not wait for a merge: push it on top.

- **Link.** `gh stack link <open's number> <next's number>`, from the bottom to the top, or `gh stack link <stack's number> <number>` for one more. Linking changes no commit, and stops and starts no round. The commands need `gh extension install github/gh-stack` once.
- **Keep it cheap.** A push below makes the last round of everything above it worthless, because each branch has to contain the one under it. So collect the fixes. When the lower branch has no open fault and no finding any more, rebase what is above on it, check the top one, which contains all, as for a later push, and push from the bottom to the top. Their last rounds run side by side. After that push to none of them unless a check is red. When each contains the one under it already, and the lowest contains `main`, nothing has to be pushed.
- **Merge.** Mark each as ready. `gh stack merge <number> --squash --yes` with the number of a pull request merges it and all below it, or none of them. It makes one commit for each on `main`, in their order. What is above stays open.
- **A red one** holds up only what is above it. The green part below can be merged first. GitHub then rebases the rest onto the new `main` by itself within seconds, with the same content and authors, and starts a round for each (seen twice on 2026-12-26). That changes the commits of those branches: `git fetch` and compare before you go on there, and never push the old branch over it. A pull request that lies on the stack but is not linked into it stays on the old commits: do steps 6 to 8 for it. The rest needs a green round on the new `main` in both cases.
- **What does not need the red one** need not wait above it: dissolve the stack, move that branch with `git rebase --onto`, and link the others again. Put what is small and nearly finished at the bottom.
- **Size.** A stack is no reason for a large pull request. Cut a large group into parts that can be read alone, each with its own.
- **Back out.** `gh stack unstack <stack's number>` dissolves the stack and leaves the pull requests as they are.

## Under a coordinator

Several sessions can port at the same time when a session named `Coordinator` divides the work, see `coordinator.md`. A session that it started, or that it gave work to, differs in these points:

- Work in your own worktree, never in the directory of another session. Before the first gate, link `upstream`, `upstream_packages` and `parity/node_modules` to those of the main directory as shown above and run `flutter pub get --enforce-lockfile`. Do not commit the links. Never `cd` through one of them: the session is then outside of its worktree, and its guard can refuse every command. Name paths from the root of the worktree.
- Port only the units you were given. If you need another one, ask for it.
- Write to `Coordinator` by this name, never to the address from which its last message came: a new session takes the name over, the address ends with the old one.
- Send every question to `Coordinator` by message, at once, also one that the owner must answer. Never wait for an answer in your own window, where nobody reads it. Say what you need, the choices and what you recommend, and go on with work that does not depend on the answer.
- When CI is green and no finding of the review is open, mark the pull request as ready, send its number to `Coordinator` and do not merge. Rebase when it asks for it.
- Do not hold finished work back for a merge. Push it on top of the open pull request that `Coordinator` names, also one of another session, unless it asks you to wait because the jobs are needed for a last round.
- Report also when the assigned work is finished, when a unit becomes `partial`, and when a gate on `main` fails. Send nothing else: no progress, no thanks and no confirmation, because each message costs the receiver a call with its whole context. Put what belongs together into one message, with the numbers and the head commits.

## When something does not work

- After three different attempts at one unit, set it to `partial`, write what was tried and the evidence into its area's notes, open an issue labeled `blocked`, and take other work.
- A flaky check is a bug to fix, not a reason to run it again until it passes.
- Never hold back a failure: the row, the pull request and the report say the same.

## When to ask the owner

Only when all remaining work is blocked, or for a change of scope, architecture, a gate's limit or the branch protection. Under a coordinator, ask through it. Real Telex input needs a recording by the owner; use simulated input until then, and keep the row `partial`.

## Done

Every row is `verified`, or `skip` with a reason, and all gates pass on `main`.
