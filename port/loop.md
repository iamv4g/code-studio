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

1. Start from a clean, fresh `main`. If a pull request of an earlier iteration is open, finish it first.
2. Choose the next units in the order above whose dependencies are ported. Keep the change small enough to review: usually one to five files.
3. Follow `port-module`, then `verify-module` by the agent `port-reviewer`, then `ship-change`.
4. Continue with the next iteration.

A row of `src/vs/base` or `src/vs/platform` is added to `units.tsv` when its port starts. Port only what a unit needs.

## When something does not work

- After three different attempts at one unit, set it to `partial`, write what was tried and the evidence into its area's notes, open an issue labeled `blocked`, and take other work.
- A flaky check is a bug to fix, not a reason to run it again until it passes.
- Never hold back a failure: the row, the pull request and the report say the same.

## When to ask the owner

Only when all remaining work is blocked, or for a change of scope, architecture, a gate's limit or the branch protection. Real Telex input needs a recording by the owner; use simulated input until then, and keep the row `partial`.

## Done

Every row is `verified`, or `skip` with a reason, and all gates pass on `main`.
