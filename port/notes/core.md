# common/core

- **`Position` and `Range` do not override `==`.** Upstream compares with `===`, which is identity, wherever it does not call `equals` or `equalsRange`. An override would hide places where the port must choose.
- **`isIPosition` and `isIRange` test the type.** Upstream looks for number fields, because any object literal can be a position. In Dart only a class that implements the interface can.
- **`| 0` in `compare` and `compareRangesUsingStarts` is `toSigned(32)`, and it matters.** `lineRange.ts` (`toInclusiveRange`) uses `Number.MAX_SAFE_INTEGER` as a column, which `| 0` turns into -1. Dropping it reversed the order of such ranges. An independent review found this; the scenarios had generated only small numbers.
- **`Selection` must override `toJson`.** Upstream's `Range.toJSON` returns `this`, so a selection serializes its own fields as well.
- **`ISingleEditOperation` is a class with final fields**, because upstream creates it from object literals and never assigns `range`, `text` or `forceMoveMarkers` again. It does add `identifier` and `_isTracked` later, to objects that `EditOperation.replace` returned (`snippetSession.ts`, `cursor.ts`): those ports must create an `IIdentifiedSingleEditOperation` instead.
- **`RGBA8` takes integers.** Upstream's `| 0` also cuts fractions, but its callers round first or pass the components of an `RGBA`, whose constructor cuts them. The port of `RGBA` in `base/common/color.ts` must keep that.
- **`CharacterClassifier.get` returns the default for a stored 0** outside of 0 to 255, because upstream uses `||`. The port keeps that.
- **The `protected` members of `CharacterClassifier` are private.** Only `WrappingCharacterClassifier` (`monospaceLineBreaksComputer.ts`) reads them, in its `get`; `super.get(charCode)` gives the same there.
- **`CharacterClassifier` takes integers.** Some upstream callers pass `charCodeAt` of an empty string, which is `NaN` (`suggestCommitCharacters.ts`, `formatActions.ts`, `parameterHintsModel.ts`): their ports must handle that.
