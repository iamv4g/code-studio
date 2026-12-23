---
name: verify-module
description: Check a ported module against upstream before its ledger row becomes verified. Use after port-module, or when a port behaves differently from VS Code.
---

# Verify a module

Try to prove the port wrong.

In Claude Code the agent `port-reviewer` does this. It fixes the model and the effort, so that the check does not depend on the session that asks for it. Do not pass another model.

1. **Members.** List the exported members upstream and in Dart. Each missing one is a gap.
2. **Interfaces.** Read the unit's rows in `port/ledger/interfaces.tsv`. Run `dart run tools/scan_interfaces.dart NAME` for each and look at the places it lists: does the reason hold?
3. **Tests by hand.** Compare the assertions of each test with upstream, not only the names. Look at the tests the name check cannot see: computed names and helper-declared tests.
4. **Silent differences.** Go through the table of `ts-to-dart` against the diff: sorting, division, remainder, bit operations, string bounds, falsy values.
5. **Dart style.** Compare the code with `port/notes/style.md`. Look at each `==` on objects: was it `===` upstream?
6. **Untested paths.** For branches no upstream test reaches, run the upstream TypeScript and the Dart port on the same inputs, including empty input, surrogate pairs, CRLF and the last line. Keep useful cases as Dart tests without the `Upstream:` marker.
7. **Cost.** The complexity must match upstream's. Watch for string concatenation in loops, `List.insert` at the front and repeated `substring`.

Every finding is fixed, or the row stays `partial` with a note.
