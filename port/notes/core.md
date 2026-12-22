# common/core

- **`Position` and `Range` do not override `==`.** Upstream compares with `===`, which is identity, wherever it does not call `equals` or `equalsRange`. An override would hide places where the port must choose.
- **`isIPosition` and `isIRange` test the type.** Upstream looks for number fields, because any object literal can be a position. In Dart only a class that implements the interface can.
- **`| 0` in `compare` and `compareRangesUsingStarts` is `toSigned(32)`, and it matters.** `lineRange.ts` (`toInclusiveRange`) uses `Number.MAX_SAFE_INTEGER` as a column, which `| 0` turns into -1. Dropping it reversed the order of such ranges. An independent review found this; the scenarios had generated only small numbers.
- **`Selection` must override `toJson`.** Upstream's `Range.toJSON` returns `this`, so a selection serializes its own fields as well.
