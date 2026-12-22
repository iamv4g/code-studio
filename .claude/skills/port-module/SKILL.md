---
name: port-module
description: Translate one upstream VS Code editor module to Dart together with its tests. Use for any ledger unit that is todo or partial.
---

# Port a module

1. **Find the unit.** `rg '<file>' port/ledger/units.tsv`. If its package is `tbd`, decide it by the rule in `ARCHITECTURE.md`. Read the notes of its area.
2. **Read all of the upstream file** and the tests that cover it (`rg -l '<module name>' upstream/src/vs/editor --glob '*.test.ts'`). List its imports: a dependency that is not ported comes first, or is a gap you name.
3. **Port the tests first**, at the mirrored path, starting with `// Upstream: <path>`. Keep names, order and values. Do not leave out a hard case.
4. **Translate the code** at the mirrored path with upstream's header. Keep the order and the names of members, so that a later upstream diff can be applied. Read the `ts-to-dart` skill first. Do not improve the algorithm.
5. **Run it on both platforms:** `dart run tools/check.dart vm web`.
6. **When a test fails, the port is wrong** until upstream's source shows otherwise. Do not adjust the expectation.
7. **Update the ledger row:** Dart path, tests, status. `partial` needs a note that names every open gap. Write decisions and traps into `port/notes/`.
8. Follow `verify-module` before setting `verified`, then `ship-change`.

Done when `dart run tools/check.dart` passes and the row describes what is really there.
