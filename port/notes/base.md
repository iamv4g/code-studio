# base/common

- **Only what the editor needs is ported.** A row of `src/vs/base` or `src/vs/platform` enters `units.tsv` when its port starts; `tools/sync_ledger.dart` then adds the upstream test file of the same name. Some tests are elsewhere (`observable.ts` has `test/common/observables/observable.test.ts`), and the tool does not report them: search for tests that import the module, name the file in the `Upstream:` line, and run the tool again.
- **`toUint32` gives a negative number from 2^31 up to 2^32 - 1**, because upstream ends with `v | 0`. The port keeps that.
- **`toUint8` takes fractions.** The minimap passes them and relies on the cut.
