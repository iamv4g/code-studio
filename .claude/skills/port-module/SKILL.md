---
name: port-module
description: Translate one upstream VS Code editor module to Dart together with its tests. Use for any ledger unit that is todo or partial.
---

# Port a module

1. **Find the unit.** `rg '<file>' port/ledger/units.tsv`. If its package is `tbd`, decide it by the rule in `ARCHITECTURE.md`. Read the notes of its area.
2. **Read all of the upstream file** and the tests that cover it (`rg -l '<module name>' upstream/src/vs/editor --glob '*.test.ts'`). List its imports: a dependency that is not ported comes first, or is a gap you name.
3. **Decide its interfaces.** Give each one a row in `port/ledger/interfaces.tsv`, by the rules in `port/README.md`. `dart run tools/scan_interfaces.dart NAME` shows how upstream uses it.
4. **Port the tests first**, at the mirrored path, starting with `// Upstream: <path>`. Keep names, order and values. Do not leave out a hard case.
5. **Translate the code** at the mirrored path. Keep the order and the names of members where nothing speaks against it, so that a reviewer can compare the two. Read the `ts-to-dart` skill and `port/notes/style.md` first. Write native Dart. Use another algorithm or data structure where it is faster, measured with a program in `parity/benchmark`, and write it down in `port/notes/`.
6. **Run it on both platforms:** `dart run tools/check.dart vm web`.
7. **When a test fails, the port is wrong** until upstream's source shows otherwise. Do not adjust the expectation.
8. **Compare with upstream.** Add a parity scenario that calls every public member, and use `coordinate` for lines and columns, so that large values occur. Compare identity where upstream makes a new object or returns the same one; JSON hides it. Then run `dart run parity/bin/parity.dart --cases=1500`; CI compares 20000 for each scenario. For a stateful class, generate a sequence of operations and return the state after each one.
9. **Test the tests:** CI tries the faults of the whole change when the draft pull request opens, see `port/loop.md`. On the machine, `dart run tools/mutate.dart <dart file>` is for a small file or a survivor that you fix. For each survivor add a test or better inputs. Explain it in `equivalent_mutants.tsv` only if it cannot change the behavior.
10. **Update the ledger row:** Dart path, tests, status. `partial` needs a note that names every open gap. A row that stays `todo` although it has a Dart file names its tests too: `tools/mutate.dart` runs only the tests of the row. Write decisions and traps into `port/notes/`. Then run `dart run tools/status.dart`.
11. Have `verify-module` done by the agent `port-reviewer`, or by another agent that did not write the port, before setting `verified`, then `ship-change`.

Done when `dart run tools/check.dart` passes and the row describes what is really there.
