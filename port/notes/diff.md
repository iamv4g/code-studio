# common/diff

The comparison of two texts: `src/vs/editor/common/diff` and `src/vs/base/common/diff`. It is a pure function of the lines and the options, so that an application can run it in an isolate or a web worker.

## What a diff is made of

- **The functions of `rangeMapping.ts` that take a mapping are methods of it,** see [naming.md](naming.md). Left out is what only the inline completions call, which are out of scope, or nothing: `fromEdit`, `fromEditJoin` and both forms of `join` of `RangeMapping`, and `LineRangeMapping.changedLineCount`.
- **`ChangedLines` (upstream `IChange`) is in `range_mapping.dart`,** not beside the old algorithm. In upstream the two files import each other. Here only the old algorithm needs the other. `ILineChange` and `ICharChange`, which extend it, keep the names `LineChange` and `CharChange` for the old algorithm.
- **`toValidRangeMapping` is `toRangeMapping2`.** It takes a valid diff, as its comment upstream says. Upstream also moves lines outside of the text into it; no diff has them, and here they throw.
- **The mappings have no `==`,** because upstream has no `equals` for them and keeps `DetailedLineRangeMapping` in a `Set` by its identity.
- **No limit of time is null, not 0,** and the limit is a `Duration`: `maxComputationTimeMs: 0` is `maxComputationTime: null`. `Duration.zero` throws, as a negative limit does upstream. Whoever reads the option `maxComputationTime` of the diff editor has to turn its 0 into null.

## The algorithms

- **A sequence gives its elements as one `Int32List`,** where upstream asks for each with `getElement(offset)`. The algorithms compare two numbers of a list then, without a call.
- **`computeMyersDiff` and `computeDynamicProgrammingDiff` are functions** where upstream has a class with one method for each, and no state. Nothing uses their interface `IDiffAlgorithm` as a type.
- **Myers finds equal elements that upstream misses.** This is a deliberate difference that a user can see. Upstream keeps what it knows of each diagonal in arrays that grow when something is written. When there are more edits than the second sequence has elements, a diagonal can be read before it was written. Inside of the array it is 0, which does no harm, but after its end it is `undefined`: the position becomes `NaN`, and the way there is lost. `[4, 3, 1, 4, 5, 4, 1, 1, 2, 0]` and `[0]` have nothing in common for upstream. Here the arrays grow before anything is read. The result is then the shortest one, which the algorithm promises: of all 114660 pairs of a sequence of 1 to 12 and one of 1 to 3 elements, over two symbols, upstream is longer in 468, never shorter, and gives another one of the same length in 266: there the port differs without being shorter. In whole diffs of files it is rare: 10 of 1380, which are 690 changes of files in the history of this repository, in both directions. The scenario `diffAlgorithms` gives upstream large arrays; then all results are the same. It does so from outside: while upstream computes, `Int32Array` is a class that makes no array shorter than 1000. The files in `upstream/` are as they are, and nothing else of the algorithm is replaced. `diff_algorithms_test.dart` has the short example.
- **`DynamicProgrammingDiffing` keeps one row of scores and of lengths** instead of three tables, and one byte for the direction of each pair. An element was aligned with the one before it exactly when its length is not 0, so that the direction need not be asked for that.
- **The time is asked for once for each row,** upstream for each pair of elements. A row has at most 1700 pairs in a diff.
- **`DateTimeout` uses a `Stopwatch`,** which does not jump when the clock of the machine is set. `disable`, for a debugger, is left out.
- **`LineRangeFragment` counts the characters of its lines in sorted lists.** Upstream numbers each character that ever occurred, for as long as the program runs, and compares lists of that length.
- **Left out because nothing calls it:** `SequenceDiff.assertSorted` (behind a constant that is false) and `intersectsOrTouches`. `Array2D` is a list with an index.
