# Agent instructions

code-studio ports the VS Code 1.151.0 editor to Dart. Read [ARCHITECTURE.md](ARCHITECTURE.md) before the first change. The owner's message wins over this file; this file wins over a skill.

## Start of a session

1. Read the table at the top of [port/STATUS.md](port/STATUS.md) and its section "Next": progress and what is next. Of "Open problems", the half-finished units, read only the lines of the files you work on, with `grep`. The file is generated from the ledger and CI rejects an old one.
2. `git status`, then `gh pr list` and `gh issue list --label blocked` and `--label needs-owner`: work in flight and open questions.
3. Finish what is in flight before starting something new. Continue with [port/loop.md](port/loop.md), or with [port/coordinator.md](port/coordinator.md) if the session is named `Coordinator`.

## Rules

- **Upstream gives the frame, not the limit.** It says what the editor does: the same behavior in valid use, and all of its tests. How the code does it is ours. Where Dart can do clearly better, do it: a crash or a hang that cannot happen, a wrong state that does not compile, less work for the same result.
- **Faster than upstream.** That is the aim for everything a user does: open, type, undo, search, scroll. Choose the data structure and the algorithm for it, also when they are not those of upstream. An operation that stays behind has its numbers and its reason in [port/notes/speed.md](port/notes/speed.md), and the owner is told. Speed never pays with a wrong result: the upstream tests and the comparison with upstream stay.
- **Lighter than VS Code.** The app takes as little of the machine as it can, and less than VS Code with the same file and the same work: memory, processor, graphics and battery. At rest nothing runs that does not have to. Of two ways that a user finds equally fast, take the lighter one. Where speed costs memory, measure both, keep within both aims, and drop what is kept when it is no longer needed. What takes more than VS Code has its numbers and its reason in [port/notes/speed.md](port/notes/speed.md), and the owner is told.
- **A later update from upstream is no reason to hold back.** Once the foundation stands, the project goes its own way.
- **Prove what is better.** Measure it, or run the case in both, best in VS Code itself with a control beside it. Write each deliberate difference down in `port/notes/` with its reason, so that a reader knows it is meant. A user who would notice it in valid use is a reason to ask the owner first.
- **Write native Dart.** Behavior comes from upstream, expression from Dart: primary and named constructors, sealed classes, records, patterns, extension types, dot shorthands. See [port/notes/style.md](port/notes/style.md).
- **Never edit `upstream/`.**
- **No AI attribution** in commits, pull requests or release notes: no co-author line, no "generated with". A hook and CI reject it.
- **English** in code, comments, documents, commits and pull requests. Talk to the owner in Vietnamese.
- **The ledger tells the truth.** A unit is `verified` only when its upstream tests are ported and pass. Never weaken, rename or delete a test to make it pass; an upstream test that cannot apply gets a row with its reason in `port/ledger/excused_tests.tsv`.
- **Gates are not yours to loosen.** Do not change `port/gates.json`, remove a check from CI or shrink the inputs of a scenario without the owner's agreement. An entry in `equivalent_mutants.tsv` or `excused_tests.tsv` needs a reason that a reader can verify.
- **`donaco` stays pure Dart.** Do not widen the allowlist in `tools/lib/purity.dart` without the owner's agreement.
- **The repository is public.** No credentials, personal data or local paths.
- Translated files carry no copyright header. Microsoft's notice is in `NOTICE`, and every package that contains ported code has its own copy of `LICENSE` and `NOTICE`.
- Do not start porting a module the owner has not agreed to.

## Tokens

Each call of a tool sends the whole context again. In December 2026 more than half of the cost was this reading, not the work. The owner agreed to these rules on 2026-12-28.

- **Few calls.** Put commands that do not depend on each other into one call, and also a chain whose steps need no decision between them: edit, format, analyze and the tests of the change. Do not ask at intervals for what reports by itself.
- **Short output.** Let a command print what the next step needs: the failures of a test run, `git diff --stat` before a diff, `grep -c` or `-l` before the lines, a part of a file instead of all of it. This never applies to what has to be read in full, such as the upstream code of a port and the diff of a review.
- **Sessions that end.** A session ends with its work and does not take the days before into the next one, see "One session, one group" in [port/loop.md](port/loop.md).

## Commands

| Task | Command |
|---|---|
| All checks | `dart run tools/check.dart` |
| One group | `dart run tools/check.dart static` (or `vm`, `web`, `flutter`) |
| Compare with upstream | `dart run parity/bin/parity.dart` |
| Find upstream tests that are not ported | `dart run tools/check_tests.dart` |
| Test the tests | `dart run tools/mutate.dart FILE` |
| Fetch upstream | `dart run tools/fetch_upstream.dart` |
| Show how upstream uses an interface | `dart run tools/scan_interfaces.dart NAME` |
| Update `port/STATUS.md` | `dart run tools/status.dart` |
| Refresh the ledger's lists | `dart run tools/sync_ledger.dart` |
| Show how full the sessions are | `dart run tools/sessions.dart` |
| Remove ended sessions that nothing needs | `dart run tools/clean_sessions.dart` |

## Skills

In `.claude/skills` (`.agents/skills` links to it):

- `port-module`: translate one upstream module with its tests.
- `verify-module`: check a port independently before it is called `verified`.
- `ts-to-dart`: where the two languages differ silently.
- `ship-change`: branch, pull request, CI and merge.

In `.claude/agents`, with a fixed model and effort for Claude Code:

- `port-reviewer`: does `verify-module` independently.
- `upstream-search`: lists and counts in the VS Code sources.

Port in the main session, which knows the decisions made so far. Add an agent only for work that needs a view of its own, or that would fill the context with output nobody reads again.

For general Dart and Flutter work, use the skills of the [`dart-flutter` plugin](https://github.com/flutter/agent-plugins) when it is installed: static analysis, unit and widget tests, coverage, layout problems, FFI. This repository does not copy them. Where they disagree with this file, this file wins.
