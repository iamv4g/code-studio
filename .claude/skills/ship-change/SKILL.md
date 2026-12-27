---
name: ship-change
description: Commit, open a pull request, wait for CI and merge in this repository. Use when a change is ready to leave the machine.
---

# Ship a change

`main` is protected. Every change goes through a pull request.

1. Start from a fresh `main`: `git switch -c <type>/<topic> origin/main`. The port loop may start one group ahead, see "While the review and CI run" in `port/loop.md`.
2. Run `dart run tools/check.dart`, and after the first push only its group `static` and the tests of what changed: CI runs everything again. Do not push while something fails.
3. Commit as `type(scope): subject`, with `feat`, `fix`, `test`, `docs`, `refactor`, `perf`, `ci` or `chore`. No AI attribution, in the commit or in the pull request.
4. Push the branch and open the pull request with `gh pr create --assignee iamv4g`. Every pull request is assigned to the owner. The body says what changed, which ledger rows moved, which checks ran with their result, and what is still open. Refer to the stage's issue (`Part of #N`, from `port/stages.json`); write `Closes #N` only when the stage is finished. For one that lies on another, choose the base before the push: the check `text` fails when the newest round began on another base. `gh stack link STACK PR` always puts it on the very top of the stack and changes its base to that; for a place in the middle, dissolve the stack and link all of them again in their order.
5. Wait with `gh pr checks <n> --watch`, in the background. Fix failures on the branch. Never bypass or weaken a check. One result only looks like a failure: when no machine took `fonaco (macOS)` and `fonaco (macOS, Intel)` passed in its place, the first stays "cancelled", so that GitHub calls the whole round cancelled and `--watch` ends with an error. What counts then is `gates`: if it is green, start nothing again.
6. When CI is green: `gh pr merge <n> --squash --delete-branch`. A port session under a coordinator reports the number instead, see `port/loop.md`.

Never force-push to `main` and never change the branch protection without the owner's agreement.
