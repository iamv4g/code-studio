# base/common

- **Only what the editor needs is ported.** A row of `src/vs/base` or `src/vs/platform` enters `units.tsv` when its port starts; `tools/sync_ledger.dart` then adds the upstream test file of the same name. Some tests are elsewhere (`observable.ts` has `test/common/observables/observable.test.ts`), and the tool does not report them: search for tests that import the module, name the file in the `Upstream:` line, and run the tool again.
- **`toUint32` gives a negative number from 2^31 up to 2^32 - 1**, because upstream ends with `v | 0`. The port keeps that.
- **`toUint8` takes fractions.** The minimap passes them and relies on the cut.
- **`errors.ts` has only what the editor and its part of `base/common` use.** Not ported:
  - `illegalArgument`, `illegalState`, `NotSupportedError`, `NotImplementedError` and `ReadonlyError`: the SDK has errors for them, see the table in [naming.md](naming.md).
  - `canceled`, `canceledName` and `isCancellationError`: `CancellationError` and its type are enough, see the same table.
  - `ErrorNoTelemetry`, `PendingMigrationError`, `ExpectedError`, `isSigPipeError`, `getErrorCode` and `getErrorMessage`: neither the editor nor `base/common` uses them.
  - `transformErrorForSerialization`: only `worker/webWorker.ts` uses it. `transformErrorFromSerialization`: only tests do. Decide with the port of the editor worker how an error leaves an isolate or a web worker.
- **Error handlers and listeners get the stack trace as a second argument**, because a Dart error that was not thrown has none. `onUnexpectedError(error, stackTrace)` can be passed to `catchError`. Without a trace it takes the one of the error, or the current one.
- **A canceled operation is recognized by its type only.** Upstream also accepts any error with the name and message `Canceled`, which it needs for errors that were serialized or made by `canceled()`.
- **Unbinding an error listener twice removes the last listener**, as upstream's `splice(-1, 1)` does. The port keeps that.
