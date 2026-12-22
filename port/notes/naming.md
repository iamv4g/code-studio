# Naming

Names follow upstream, except:

- **A static that takes an object of its class becomes a method of the object**, and when upstream has both, only the method remains: `Range.containsPosition(range, position)` is `range.containsPosition(position)`. Dart does not allow a static and an instance member with one name. Where the object may be null, the caller decides. Agreed with the owner on 2026-12-23; the suffix `Of` of before is gone.
- **Where the two cannot be one, the static gets a name that says what it does:** `LineRange.join(list)` becomes `joinAll`. Other examples are `RangeMapping.join`, `EditorCommand.runEditorCommand`, `ReplacePiece.staticValue` and `PositionOrRange.position`. A named constructor clashes with an instance member in the same way.
- **`getX()` becomes the getter `x`.** `isX()` keeps its name and becomes a getter.
- **`with` becomes `copyWith`.** It is a reserved word.
- **`toJSON` becomes `toJson`**, which `jsonEncode` calls.
- Files are in snake case.
- **Constants and enum members are in lower camel case**, as Dart's lints require: `RGBA8.Empty` is `RGBA8.empty`, `SelectionDirection.LTR` is `SelectionDirection.ltr`, `EDITOR_MODEL_DEFAULTS` is `editorModelDefaults`.
- **A member with a leading underscore that other files use loses it:** `RGBA8._clamp` is `RGBA8.clamp`. In Dart it would be private to its file.
- `_...Brand` fields are left out: Dart types are nominal.
- **`CharCode` keeps upstream's names**, against the lint: `A` and `a` would become the same name.

## Converted members

To find the Dart form of an upstream call:

| Upstream | Dart |
|---|---|
| `IPosition`, `IRange`, `ISelection` | `Position`, `Range`, `Selection` |
| `position.with(line, column)` | `position.copyWith(lineNumber: line, column: column)` |
| `a.equals(b)`, `Position.equals(a, b)` | `a == b` |
| `Position.compare(a, b)` | `a.compareTo(b)` |
| `position.clone()`, `Position.lift(position)`, `Selection.liftSelection(selection)` | The object itself: it cannot change |
| `Position.isIPosition(x)`, `Range.isIRange(x)`, `Selection.isISelection(x)` | `x is Position`, `x is Range`, `x is Selection` |
| `range.getStartPosition()`, `range.getEndPosition()` | `range.startPosition`, `range.endPosition` |
| `Range.areIntersecting(a, b)`, `areIntersectingOrTouching`, `areOnlyIntersecting` | `a.isIntersecting(b)`, `isIntersectingOrTouching`, `isOnlyIntersecting` |
| `Range.equalsRange(a, b)` with `a` or `b` possibly null | `a == b`, or `a?.equalsRange(b) ?? b == null` when one may be a selection |
| `Range.lift(range)` with a possible null | `range == null ? null : Range.lift(range)` |
| `a.equalsSelection(b)`, `Selection.selectionsEqual(a, b)` | `a == b` |
| `selection.getPosition()`, `getSelectionStart()`, `getDirection()` | `selection.position`, `selectionStart`, `direction` |
| `Selection.createWithDirection(...)` | `Selection.withDirection(...)` |
| `rgba.equals(other)` | `rgba == other` |
