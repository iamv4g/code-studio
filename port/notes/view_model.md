# common/viewModel, common/viewLayout and modelLineProjectionData.ts

## Lines and their projection

- **`ModelLineProjectionData` has one list of `LineInjection`**, each an offset with its options. Upstream has two lists of the same length that are null together. A line without injected text has an empty list.
- **The decorations of injected text are a method of the projection data**, `getInlineDecorations(baseViewLineNumber)`. Upstream has a class `InjectedTextInlineDecorationsComputer` with a context of five functions, which gives it the fields of that object. The number of the first line in the view is all that is not in it.
- **`getInjectedText` returns the options** of the text at a place, upstream an object `InjectedText` around them.

## Decorations

- **`isVisibleIn`, `isInComment` and `isInString` belong to `ModelDecoration`**, as an extension in `view_model_decoration.dart`. Upstream has functions that take the model and the decoration.
- **`InlineModelDecorationsComputer` has no `onlyMarginDecorations`.** `viewModelDecorations.ts` is its only user. Its `getDecorationsOnLine` can pass it on, but no caller there sets it. The option is still there where the model is asked.
- **`reset` stands for `onModelDecorationsChanged` and `onLineMappingChanged` too**, which do the same upstream.
- **The segments of a line come from the function `normalizeLineDecorations`**, upstream `LineDecorationsNormalizer.normalize`. The decorations have to be in the order of `LineDecoration.compareTo`.
- **`LineDecoration.equalsArr` is left out.** `LineDecoration` has `==`, so that `ListEquality` compares two lists.
- **The lines without decorations share one constant list** in `ViewDecorationsCollection` and in `getInlineDecorations`. Whoever puts decorations together makes a new list.

## Margins

- **`GlyphMarginLanesModel` has a byte for each line**, upstream three bits. Finding the lanes of a line is one look at a table of eight sets. `reset`, which runs when decorations or widgets of the margin have changed, only clears the lines that were filled; clearing all took 60 µs for 100000 lines. Upstream clears all and takes 2 µs in total, as the port does now.
- **A line behind the last one has only the lanes that every line has.** Upstream can put the bits of a range that goes on behind `maxLine` there, up to the end of its last byte. The view never asks for such a range.
- **Kept as upstream: `reset` keeps the lanes that every line has.** After one decoration has asked for it, the lane stays in the editor.
- **`OverviewZoneManager.setZones` leaves the list of the caller as it is**, upstream sorts it. A manager that starts computes the places of all its zones; upstream takes those that another manager has given to the same zones.
