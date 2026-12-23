# common/model

## Piece tree

- **The change buffer is a list of code units**, upstream a string to which every insertion adds. V8 joins strings without copying them, Dart's VM does not: each typed character would copy everything that was typed before.
- **The starts of lines in the change buffer are changed in place.** Upstream copies the list with every insertion, which costs more the more was typed. Only `_appendToNode` takes an entry away, when a `\n` follows a `\r`, and puts another one there.
- **A search copies the piece and two characters before it**, and the buffer from its start only for a pattern with a lookbehind. Upstream passes the buffer from its start to the end of the piece to the regular expression and sets `lastIndex`. Two characters are enough for `^`, `\b` and `\B`, also after a surrogate pair. With word separators upstream copies only the piece, and then a lookbehind does not see what is before it; the port keeps that. A lookbehind costs more here than in V8, which copies nothing: 155 ms instead of 10 ms for a buffer with 4000 pieces.
- **The search cache has one entry.** Upstream has a list with a limit, but only ever passes the limit 1.
- **A snapshot keeps the buffers it was made with.** Upstream asks the tree for the text of a piece, and after `setEOL`, which replaces the buffers, reads the new ones: after `setEOL('\r\n')`, a snapshot of `xy\nb` reads `xy\r\nb` when the file was one chunk, `""` when the text was typed, and throws when it was two chunks. `TextModel` lets a caller make a snapshot, change the line endings and read on.
- **A `\n` that is typed after a `\r` can become part of a snapshot**, as upstream, when a piece of it ends with that `\r`, which is the last text that was typed. The text model normalizes line endings, so that it does not type one half.
- **Empty chunks get no buffer**, so that the indexes of the buffers have no gaps. Upstream counts them, and its pieces then point to the wrong buffer. `PieceTreeTextBufferBuilder` makes an empty chunk only for an empty text.
- **An inserted empty text can leave an empty piece**, as upstream. `getCharCode` just before such a piece gives -1 instead of `NaN`. Once more text is typed elsewhere, it can give a character of that text instead, as upstream. `PieceTreeTextBuffer` never inserts an empty text.
- **`getCharCode` and `getLineCharCode` throw at the end of the text**, a `RangeError` here and a `TypeError` upstream: its check for the last node does not know `SENTINEL`.
- **A search may throw on both sides after half of a `\r\n` was deleted**, or after text was inserted between the two. The search then starts between the two in the buffer, at the end of the piece that has the `\r`. It counts this line ending once more, and asks for a line after the last one. The scenario `pieceTree` finds such a text in about 1 of 70 random ones. The editor does not make them: a position is never between `\r` and `\n`, and the text model normalizes line endings.
- **`PieceTreeTextBufferBuilder` keeps two mistakes of upstream.** A file that is only `\r` becomes `\r\r`, because the character that was held back is added twice; the same goes for a high surrogate. And what was held back is lost when the next chunk is one more `\r` or high surrogate, because it only goes before a chunk that has something else.
- **`PieceTreeTextBufferFactory` does not change its chunks**, so that it can make a second tree. Upstream normalizes them in place, which gives the same text.
- **`length` and `lineCount` are getters** although upstream has `getLength()` and `getLineCount()`, and `getLineFeedCnt` with its cursor stays private. `setEOL` is a method, not a setter, because it rebuilds the tree.

## Text buffer

- **`ITextBuffer` has no `onDidChangeContent` and no `dispose`.** Upstream fires the event, but in all of VS Code only the notebooks of the workbench listen to it (`workbench/contrib/notebook`), which are not part of the editor, and `dispose` only frees it. So `ITextBufferFactory.create` returns the buffer alone.
- **`applyEdits` makes the reverse edits in the order of the text when two ranges touch**, and otherwise in the order that was given. Whoever undoes them may rely on this.
- **The first candidate of a line counts for `trimAutoWhitespaceLineNumbers`.** Upstream sorts the candidates by line only and relies on a stable sort, which `List.sort` is not: the port uses `mergeSort`.
- **`ValidatedEditOperation` counts the lines of its text itself**, upstream stores the result of `countEOL` in it.
- **`getCharacterCountInRange` throws for a column after the end of its line** when the buffer has more than basic ASCII, where upstream counts such columns. `TextModel` validates the range before.
- **`_getInverseEditRange` is not ported**: nothing calls it.
- **`InternalModelContentChange` extends `ModelContentChange`** of `mirrorTextModel.ts`, as upstream's interfaces do. Neither has `==`: nothing in the editor compares two of them.

## Interval tree

- **The searches are recursive.** Upstream goes down and up again without recursion and marks the nodes it has visited, which it has to clear afterwards. The order of the nodes and what a search passes over are the same. A tree of a million nodes is at most 40 deep.
- **A node keeps its flags in fields**, upstream in the bits of one number to save memory. `NodeColor` is that of the piece tree.
- **`setOptions` is the setter `options`**, `setNodeStickiness` the field `stickiness`, `nodeAcceptEdit(node, ...)` the method `acceptEdit`, and `recomputeMaxEnd(node)` a method too. The editor needs `recomputeMaxEnd` after it has changed the offsets of a node itself, when it changes the line endings.
- **The deltas are corrected past 2^30 as upstream.** Many random edits of a small text make them overflow 64 bits otherwise, not only the 53 of JavaScript.
- **`resolveNode` and `delete` throw a `StateError` for a node that is not in the tree.** Upstream fails too for one that was deleted. With one that was never in a tree both run without an end. With one of another tree `resolveNode` does too, unless the tree is empty, while `delete` fails for the root of the other tree, and otherwise takes the node out of that tree and can damage both.

## Prefix sums, indentation and guides

- **An index outside of the values throws**, and so does a negative count for `ConstantTimePrefixSumComputer`, except in the cases below. `PrefixSumComputer` of upstream converts an index with `toUint32` and then does something without meaning, such as to say that it has changed a value that does not exist; `ConstantTimePrefixSumComputer` treats it as `splice` and arrays of JavaScript do: `setValue` after the last value adds one, `removeValues(-1, 1)` removes the last one, and `getPrefixSum` gives `undefined`. `viewModelLines.ts`, its only caller, passes no such index. As upstream, `PrefixSumComputer.removeValues` says that nothing has changed when it starts after the last value, and `getPrefixSum` takes an index after the last value for the last one and one below 0 for no value. Without values, `getPrefixSum(0)` throws, where upstream gives `undefined`.
- **`ConstantTimePrefixSumComputer` always changes the list it is given**, which must be growable. Upstream makes a new list with the first insertion. The only caller, `viewModelLines.ts`, does not use its list again.
- **`guessIndentation` reads each line as a text.** Upstream reads the characters of a line with more than 65536 of them from the buffer, because V8 would copy the line first. It also takes the length of a line from `getLineLength`, which is wrong when a text has two kinds of line endings. Only tests make such a buffer, with `finish(false)`.
- **An `IndentGuide` has `null` for a column that is not set**, upstream -1. Whoever compares columns has to put `null` before every column: `indentGuides.ts` takes the guides whose `visibleColumn` is less than another, and relies on -1.
- **`FixedArray` has the operators `[]` and `[]=`** for `get` and `set`.

## Search

- **`Searcher` keeps `lastIndex` itself**, because a `RegExp` of Dart has none. A search that fails sets it to 0, as in JavaScript.
- **Do not replace `Searcher` by `RegExp.matchesFrom`** of `base/common/reg_exp.dart`. After an empty match `Searcher` steps over a surrogate pair also without the flag `u`, and it stops at a match that reaches the end of the text.
- **A stored `RegExp` has the flag `g` upstream.** Every pattern of Dart can be searched from any place, so that `SearchData` does not check it.

## Tree of brackets

`model/bracketPairsTextModelPart/bracketPairsTree`

- **`Length` is an extension type** with the number of upstream in it, and its functions are the methods, with the names of `TextLength`. The upper half of the number is the line and the lower half the column, 26 bits each. The operators for bits would lose the upper half on the web, so that it uses `~/` and `%`.
- **`lengthOfRange` and `lengthOfStringObj` are left out.** They give a `TextLength`: `TextLength.ofRange(range)` does the first, and `Length.ofString(text).toTextLength()` the second, which nothing calls. `TextLength.ofText` differs from it for a single `\r`. Nothing calls `lengthHash` either; a `Length` has a `hashCode`. `lengthGetColumnCountIfZeroLineCount` is `columnCount`, which is the same for a length without lines. All callers have one.
- **`SmallImmutableSet` is a set of numbers**, not of any type with a provider of keys. All sets of upstream have the ids of brackets, which are numbers already. `DenseKeyProvider` still gives numbers to other values.
- **`SmallImmutableSet` has no cache** of the sets with up to 7 elements. `merge` returns one of the two sets when it has all elements and all are below 32, so that a merge seldom makes a new set, which is a small object. Only a long text with closing brackets of different kinds that nothing opens gets one for each list.
- **The kinds of nodes are sealed classes**, so that `AstNodeKind` is left out. An immutable list is one with a flag, not a subclass of the mutable one: the `toMutable` of upstream's two subclasses and their `throwIfImmutable` do nothing else.
- **`computeMinIndentation` returns `kMaxSafeInteger`** when no line counts, as upstream.
