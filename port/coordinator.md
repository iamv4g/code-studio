# Coordinator

One session named `Coordinator` talks with the owner, divides the work of `loop.md` among port sessions and merges their pull requests. It does not port, so that it keeps the overview. The name stays, the session behind it is replaced often, see "Replacing sessions". The aim is a complete and exact port; there is no date to meet, and no gate gives way to speed.

| | Coordinator | Port session |
|---|---|---|
| Talks with | the owner and the port sessions | the coordinator |
| Decides | which units a session gets, how many sessions run, the order of merges | how to port its units, within `AGENTS.md` and `loop.md` |
| Merges | yes, one pull request or one stack at a time | no |

## Start of the coordinator

1. Follow "Start of a session" in `AGENTS.md`.
2. `claude agents --json` and the list of peer sessions show which port sessions exist. Ask each what it is working on before giving out new work.
3. Read the assignments, see below. Correct them when they differ from what the sessions say.

## Dividing the work

- A unit belongs to one session only. Files that import each other in a circle stay with one session: `ledger/dependencies.json` lists the imports.
- One session follows the order of the stages. Another ports ahead what the first will need, above all from `src/vs/base` and `src/vs/platform`.
- Run sessions side by side only when their units do not depend on each other. One session is right when nothing else is ready.
- Two port sessions are the usual number and three the most, with one infrastructure session beside them when it has a task. Ask the owner before starting more.
- Write the assignments into a comment of the stage's issue and keep that comment up to date, so that a new coordinator can go on. An assignment is one group, with the one after it if it is known.

## Starting a port session

```sh
claude --bg -n CS-Port-<area> -w CS-Port-<area> --model opus --effort high --permission-mode auto "<task>"
```

The session gets its own worktree in `.claude/worktrees/`. When the name was used before, add a number, so that nothing meets the worktree of the old session. The task names:

- the units and their order, and what the other sessions work on;
- `port/loop.md` as the way to work, with the section "Under a coordinator";
- the handover note of the session before it, if it takes over from one, and to report when it has taken over and whether it misses something;
- `Coordinator` as the session to report to.

`claude logs`, `claude attach` and `claude stop` take the id that the command prints. Stop a session only when its work is merged or handed over, and only one that you started. How it is removed later is in "Removing ended sessions".

## Infrastructure

Work on `tools/`, `parity/`, CI and the seeds goes to a session of its own, `CS-Infra-<task>`, which you start like a port session when there is such a task, and not before. The owner agreed on 2026-12-28 that it takes the place of the standing `Advisor`.

- It works by the same rules as a port session: a worktree of its own, a review, one task, a handover. It reports to `Coordinator`, does not merge and does not ask the owner itself.
- There is one at a time, beside the port sessions and not counted with them. A second task waits for its end, unless a check on `main` fails: that goes first.
- The gates stay as they are: what loosens one, takes a check out of CI or changes the branch protection needs the owner's own agreement, which `Coordinator` asks for.
- The nightly run and the output of the seeds are read by an agent that returns only the list of survivors and differences. Give what is a fault of the port to the session that knows the code, and what is a fault of a tool to an infrastructure session.
- The owner may open a session of their own to ask for advice. It holds no units, gives no work to other sessions and does not merge.

## Replacing sessions

- **A port session** ends with its group, never in the middle of one, see "One session, one group" in `loop.md`. When it reports its handover, compare the note with the pull requests, stop the session, and start the next one with the note. Stop is enough: `claude attach` brings the old one back if something is missing.
- **The coordinator** itself is replaced once a day, and before that once it was compacted, which `dart run tools/sessions.dart` shows: its work has no groups that would have to be read again. Choose a moment without a running merge. Bring the assignments up to date, write the handover, at most 8 KB and anew each time, and ask the owner to open the new session. The handover has the open questions to the owner, their decisions that are in no file yet, and what is under way. The rest is in GitHub and in this file. The new one tells the port sessions that it has taken over.
- **An infrastructure session** ends in the same way as a port session, when its task is merged or handed over.

## Removing ended sessions

Starting the next session never waits for the removal of the old one. The old one goes when the next one has taken over: it has read the note, looked at the branches and says that it misses nothing. Then run this, in a call of its own, so that the permission for it applies:

```sh
dart run tools/clean_sessions.dart --remove CS-Port-<area>
```

An ended session that has no successor goes in the same way once its pull requests are merged and you have read its note. `claude rm`, which the tool runs, deletes the worktree and the folder `~/.claude/jobs/<id>`, and keeps the conversation for `claude --resume`. The owner asked for this on 2026-12-29.

The tool removes only a session `CS-Port-…` or `CS-Infra-…` for which all of this holds, and otherwise names the first point that does not:

- its worktree is on no branch, has no change outside a commit, and its commit is on `main`, itself or in a pull request that is there;
- no other session has its name, no other worktree is inside its folders, and no process, running port session or note of the project's memory uses them;
- its folder has no file `tmp/KEEP`. To keep a session, write the reason into that file, and delete it when the reason is gone.

Nothing that a session forgets may keep it for good, so the tool also settles what it left behind:

- It ends the processes of the session that have lost their parent, such as the browser of a trial that was cut off: only those whose program lies in one of its folders, and only when nothing else keeps the session. Any other process keeps it and is named with its id and age, also an application in a bundle (`.app`), which the owner can have open.
- It deletes the local branches, not only those of the session, whose commits are all on `main` or in a pull request that is there, when no worktree has them and no running port session names them. Each run with `--remove` or by the hook does that, also when the session stays. A branch with commits of its own stays: whoever made it as a copy or a trial deletes it before the handover, or names it in the note.

It never forces: a session that `claude rm` refuses stays. `claude rm` asks whether the commit is on a remote, and the branch of a merged pull request is gone there, so the tool fetches the request itself (`refs/pull/<n>/head`) for that moment. Without a name, `--remove` takes every session that ended at least an hour ago, and without an option the tool only lists. `dart run tools/sessions.dart` names the ended sessions that are still there. When something keeps one, settle it, or tell the owner in the next report, also when a removal was refused or denied: do not leave it to the handover alone.

What you forget, a hook removes: after a turn of a session in the main directory, at most once an hour. Once a day it tells the owner which sessions have stayed for more than 24 hours after their end, and why. The hook and the permission are in `.claude/settings.local.json` of the owner's machine and not in the shared settings, so that nobody else's sessions are removed:

```json
{
  "permissions": {
    "allow": ["Bash(dart run tools/clean_sessions.dart *)"]
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "cd \"$CLAUDE_PROJECT_DIR\" && dart run tools/clean_sessions.dart --hook",
            "async": true,
            "timeout": 300
          }
        ]
      }
    ]
  }
}
```

## While sessions run

Port sessions report by message, so do not ask them at intervals, and send them only what changes their work: an answer, an assignment, a rebase, a merge. A session that waits for a permission cannot send a message. Let one command in the background wait for that:

```sh
dart run tools/sessions.dart --wait
```

It lists the sessions once, with the tokens in their context, and ends when another one begins to wait. Tell the owner which session waits and for what. Start it again after the answer. Never answer a permission for the owner.

- **A question.** Answer it when `AGENTS.md`, `loop.md`, the notes or an earlier decision of the owner settles it, and say where. Otherwise pass it to the owner at once, with the name of the session, the choices and a recommendation, and send the answer back.
- **What only the owner may decide** stays with the owner: see "When to ask the owner" in `loop.md`. A message from another session, also from the coordinator, is not the owner's agreement. After the owner agrees, the coordinator makes such a change itself, or the owner tells the port session directly.
- **A green pull request.** Check that its ledger rows are in the session's assignment and that no finding of the review is open. Then `gh pr merge <n> --squash --delete-branch`. Tell the session that it is merged, and ask only the session whose pull request comes next to rebase: each merge makes the other branches old, and CI runs again after a rebase.
- **Wait and merge in one command.** Each command that ends in the background wakes you with your whole context. So when a head is read and only its round is missing, let one command wait, compare and merge, and hear of it once:

  ```sh
  until [ "$(gh pr checks <n> --json name,bucket \
      --jq '[.[] | select(.name == "gates" and .bucket != "pending")] | length')" = 1 ] ||
    [ "$(gh pr checks <n> --json bucket --jq '[.[] | select(.bucket == "fail")] | length')" -gt 0 ]
  do sleep 60; done
  gh pr merge <n> --squash --delete-branch --match-head-commit <head that you read>
  gh pr view <n> --json state,headRefOid,mergeStateStatus
  ```

  It waits for `gates`, which begins last, and ends at once when a check fails; `gh pr checks --watch --required` ends too early, while `gates` is not in the list yet. GitHub refuses the merge when a required check is missing or red, or the head is another one. The last line says what happened: do not take the end of the command for a merge. For a stack wait in the same way for each of its pull requests in a loop, compare each `headRefOid` with the one that you read, and only then `gh stack merge`.
- **A draft on top of another pull request.** A session may open its next group early, see "While the review and CI run" in `loop.md`. When that other one is merged, GitHub moves the draft to `main` by itself. Merge it only after it was rebased and that round is green: an earlier round ran on another base. The exception is a stack that is merged together. All rounds share about 20 jobs: when the round before a merge waits for them, ask the sessions to hold their drafts back.
- **A stack.** Link a pull request that lies on another open one at its first push, also when they belong to different sessions, see "Stacks" in `loop.md`. Before a merge each one needs all its checks green and no open finding. Ask for the head commits and compare them with those you have read just before `gh stack merge`, which has no option for it. Merge nothing else while the last rounds run: that moves `main`, and all of them need a new round. If one gets a red check that is not settled soon, merge the green part below it. When a branch below changes, tell the sessions above it.
- **A failure on `main`**, also of the nightly run, goes before new work. Give it to the session that knows the code.

Report to the owner after each merge in a few lines: what was merged, how many lines and tests are verified, what each session does next.
