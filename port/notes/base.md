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
- **`arrays.ts` has no row yet.** What the ported files import from it is in the SDK or in `package:collection`, which `donaco` may use: `Comparator`, `compareBy` and `numberComparator` are a comparison function, `sumBy` is `fold`. Port `ArrayQueue`, `binarySearch` and the others when a unit needs them.
- **`arraysFind.ts` leaves out what the SDK has:** `findFirst`, `findFirstIdx`, `findLast` and `findLastIdx` are `indexWhere`, `lastIndexWhere` and the like, and `mapFindFirst(items, f)` is `items.map(f).nonNulls.firstOrNull`, which also stops at the first result. `findFirstIdxMonotonous` is not ported because no file of the editor or of `base/common` uses it.
- **`js_number.dart` is ours.** `formatJsNumber` writes a `double` as JavaScript does, because `1.0.toString()` is `1.0` on the VM and `1` on the web. `kMaxSafeInteger` is `Number.MAX_SAFE_INTEGER`.
