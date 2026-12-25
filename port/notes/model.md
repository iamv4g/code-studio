# common/model

## Piece tree

- **The change buffer is a list of blocks of 256 characters**, upstream one string to which every insertion adds. V8 joins strings without copying them, Dart's VM does not: each typed character would copy everything that was typed before. What was added since the last read is joined when it is read, so that several edits in a row pay for that once. A list of code units, which the port had first, is as fast to add to, but slow to make a text of, above all on the web; see [speed.md](speed.md).
- **The part of the change buffer that was added last is read as it is.** Who types asks for the character before the cursor with each key, to not break a surrogate pair, and with an input method for the text that the key replaces. Everything further back joins the parts first.
- **The starts of lines in the change buffer are changed in place.** Upstream copies the list with every insertion, which costs more the more was typed. Only `_appendToNode` takes an entry away, when a `\n` follows a `\r`, and puts another one there.
- **A search for an expression copies the piece and two characters before it**, and the buffer from its start only for a pattern with a lookbehind. Upstream passes the buffer from its start to the end of the piece to the regular expression and sets `lastIndex`. Two characters are enough for `^`, `\b` and `\B`, also after a surrogate pair. With word separators upstream copies only the piece, and then a lookbehind does not see what is before it; the port keeps that. A lookbehind costs more here than in V8, which copies nothing: 155 ms instead of 10 ms for a buffer with 4000 pieces.
- **A search for a text copies the piece in parts,** 512 characters first, then twice as many each time. To copy the whole piece made the next match in a large file or in a long line slow on the VM, where a copy is not free as in V8. Only `substring` of a whole text gives the same text there, so a piece that is a whole chunk is searched at once. The parts overlap by the length of the pattern, so that a match at a border is found, and the next part starts behind it. For whole words that is also a match that is no whole word, because it hides one that overlaps it. **Do not search in the buffer itself instead:** without a match in the piece the search goes on behind it, once for each piece, which is quadratic in a file with many edits. An expression can see where its text ends, so for one the piece is still copied as a whole. A line in several pieces is joined before the search. To the end of the line the rest is not copied once more for a text, but for whole words, because the start of the range is a border for them.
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
- **The line endings of a change are counted once.** The buffer counts them when it checks an edit, as upstream, but `ValidatedEditOperation` and `ModelContentChange` carry the result as `lines`, where the raw changes, the tokens and the tree of the brackets read it. Upstream counts the text of a change again in each of them, and splits it for the tree. If a text got other line endings, or several edits became one, the text that is stored is counted when somebody asks.
- **`getCharacterCountInRange` throws for a column after the end of its line** when the buffer has more than basic ASCII, where upstream counts such columns. `TextModel` validates the range before.
- **`_getInverseEditRange` is not ported**: nothing calls it.
- **The length of a line that the buffer does not have is 0** if it comes after the last one, upstream the negative length of a line ending. `TextModel.getLineLength` throws for such a line, as upstream, and no other caller asks for one.
- **`InternalModelContentChange` extends `ModelContentChange`** of `mirrorTextModel.ts`, as upstream's interfaces do. Neither has `==`: nothing in the editor compares two of them.
- **The functions of `textModel.ts` that create a factory** are in `text_model.dart`. `createTextBuffer` is left out: it is `factory.create(defaultEol)`.
- **`createTextBufferFactoryFromStream` takes a `Stream<String>` and returns a `Future`,** which gives an error of the stream on. Its comment says what the caller must do when it decodes bytes: keep U+FEFF, which `utf8.decoder` of Dart drops, and allow malformed bytes.

## Interval tree

- **No walk marks the nodes it has visited.** Upstream goes down and up again without recursion, sets a mark on each node and has to clear it afterwards. Here the two searches go to the next node in order over the links, and all other walks are recursive; a tree of a million nodes is at most 40 deep. The order of the nodes and what a search passes over are the same. A search ends at the first node that starts after its range, because the nodes are sorted by their starts.
- **A node keeps its flags in fields**, upstream in the bits of one number to save memory. `NodeColor` is that of the piece tree.
- **`setOptions` is the setter `options`**, `setNodeStickiness` the field `stickiness`, `nodeAcceptEdit(node, ...)` the method `acceptEdit`, and `recomputeMaxEnd(node)` a method too. The editor needs `recomputeMaxEnd` after it has changed the offsets of a node itself, when it changes the line endings.
- **The deltas are corrected past 2^30 as upstream.** Many random edits of a small text make them overflow 64 bits otherwise, not only the 53 of JavaScript.
- **`resolveNode` and `delete` throw a `StateError` for a node that is not in the tree.** Upstream fails too for one that was deleted. With one that was never in a tree both run without an end. With one of another tree `resolveNode` does too, unless the tree is empty, while `delete` fails for the root of the other tree, and otherwise takes the node out of that tree and can damage both.

## Prefix sums, indentation and guides

- **An index outside of the values throws**, and so does a negative count for `ConstantTimePrefixSumComputer`, except in the cases below. `PrefixSumComputer` of upstream converts an index with `toUint32` and then does something without meaning, such as to say that it has changed a value that does not exist; `ConstantTimePrefixSumComputer` treats it as `splice` and arrays of JavaScript do: `setValue` after the last value adds one, `removeValues(-1, 1)` removes the last one, and `getPrefixSum` gives `undefined`. `viewModelLines.ts`, its only caller, passes no such index. As upstream, `PrefixSumComputer.removeValues` says that nothing has changed when it starts after the last value, and `getPrefixSum` takes an index after the last value for the last one and one below 0 for no value. Without values, `getPrefixSum(0)` throws, where upstream gives `undefined`.
- **`ConstantTimePrefixSumComputer` always changes the list it is given**, which must be growable. Upstream makes a new list with the first insertion. The only caller, `viewModelLines.ts`, does not use its list again.
- **`guessIndentation` reads each line as a text.** Upstream reads the characters of a line with more than 65536 of them from the buffer, because V8 would copy the line first. It also takes the length of a line from `getLineLength`, which is wrong when a text has two kinds of line endings. Only tests make such a buffer, with `finish(false)`.
- **An `IndentGuide` has `null` for a column that is not set**, upstream -1. Whoever compares columns has to put `null` before every column: `indentGuides.ts` takes the guides whose `visibleColumn` is less than another, and relies on -1.

## States of the lines: `textModelTokens.ts` and `fixedArray.ts`

- **`FixedArray` is a list with a gap.** Upstream's moves everything behind the place of a change, for the tokens and for the end states, so that a new line costs more the larger the file is. Here the free room of the list is where values were inserted or deleted last, and the next change near it moves little. `ContiguousTokensStore` uses it too. It has the operators `[]` and `[]=` for `get` and `set`.
- **The gap moves numbers, not references.** To move a reference costs the VM about ten times as much, because of its write barrier. With references in the list, breaking and joining lines near the start and the end of 100000 lines in turn took 1.5 times as long as upstream; now it takes a fifth. The values are in a list of their own, in the order in which they came.
- **Classes that are one here.** `TokenizerWithStateStore` is also `TokenizerWithStateStoreAndTextModel`, `TrackingTokenizationStateStore` is also `TokenizationStateStore`, and `RangePriorityQueue` is also `RangePriorityQueueImpl`.
- **The queue of invalid lines keeps its ranges as pairs of numbers** in one list, the last range first, so that taking the first line changes the end of the list. It finds a place by binary search and makes no `OffsetRange` for a line. It does not keep empty ranges. Upstream does, and no `delete` takes one away again: with one for the first invalid line `updateTokensUntilLine` would never end. No caller of upstream passes one. `removeMin` has no user.
- **`acceptChange` takes three numbers** instead of a `LineRange` and a length. `acceptChanges` is not there: its only user is the backend for tokenizers, which tells several stores of an edit and counts the lines of the text once for all.
- **`tokenizeHeuristically` returns whether the tokens are a guess,** the only member of upstream's result.
- **A line is asked for heuristically until `endLineNumber <= firstInvalidEndStateLineNumber`,** as upstream, though the end is the last line itself and not the one after it.
- **`DefaultBackgroundTokenizer` has one step waiting at most, and `dispose` cancels it.** Upstream lets a step run and then finds out that it was disposed of; a listener that changes the text during a step can also start a second chain of steps beside the first.
- **The scenarios** `rangePriorityQueue`, `tokenizationStates` and `textModelTokens` compare all but the background, which depends on the time. Its tests have a watch that counts lines, the parameter `createWatch` of `DefaultBackgroundTokenizer`. They add no empty range to the queue of upstream.

## Tokens of a text model: `model/tokens`

`abstractSyntaxTokenBackend.ts`, `tokenizerSyntaxTokenBackend.ts`, `tokenizationTextModelPart.ts` and `tokenizationFontDecorationsProvider.ts`

- **No observables.** Upstream's backend is an observable of the language, which can change between tree-sitter and a tokenizer, and the lines of a view are one too, for tree-sitter only. Without tree-sitter there is one backend for the life of the model. `AttachedViews` has an event for the lines of a view, and `AttachedViewHandler` keeps them.
- **The order of a new language** is upstream's: the tokens begin again and `onDidChangeTokens` is fired, the brackets are told, then `onDidChangeLanguage` and `onDidChangeLanguageConfiguration`. One case differs: when a listener of `onDidChangeTokens` sets another language during this, the port fires `onDidChangeTokens` for that one too. Upstream does not, because its observable is still busy with the first. No action of the scenario does this.
- **A tokenizer in the background that was replaced is not heard any more.** Upstream takes the tokens, states and fonts it still sends for those of the language of now, unless the tokenizer itself stops with `dispose`, and throws after the model is disposed of. The scenario calls none of them after that.
- **A tokenizer in the background may give tokens at once,** in `createBackgroundTokenizer`. If a listener then makes the tokens begin again, the port ends the first tokenizer and keeps the second. Upstream keeps the first.
- **A tokenizer that only verifies ends with its language too.** Upstream keeps it when the next language has no tokenizer, without a `dispose`, and still takes the fonts it sends. In the scenario upstream gets the rule of the port.
- **The lines whose tokens are a guess are requested before `onDidChangeTokens`,** and not after it. A listener that takes lines away would leave invalid lines behind the end of the text: with those upstream throws in every step of the background from then on, or in `forceTokenization` (`Start state must be defined`). In the scenario upstream gets the rule of the port.
- **An edit in a language without a tokenizer** does not count the lines of the text, as there are no tokens that could move. The same holds for the semantic tokens when there are none, and for the fonts.
- **`getTokenTypeIfInsertingCharacter` checks the position again after it made the tokens,** because a listener of `onDidChangeTokens` can change the text or the language. Upstream uses the old position in the new text, and throws for the line behind the last one, or when the language has no tokenizer any more. The port returns `other` for both.
- **`setPartialSemanticTokens` takes no `null`.** The interface of upstream allows it, but the store then throws.
- **The options of a font are made once for each token with a font,** upstream with every query. They go through `ModelDecorationOptions`, as those of any decoration.
- **A visible range that ends at the first line without tokens gets none at once,** as upstream: the background comes to that line next. See `tokenizeHeuristically` above.
- **The scenario `textModel`** has the tokens too, with a tokenizer in the background that the input moves by hand. It leaves out our own one in the background and the 50 ms after a view has scrolled; `tokenization_text_model_part_test.dart` tests both with a time of its own.

## Search

- **`Searcher` keeps `lastIndex` itself**, because a `RegExp` of Dart has none. A search that fails sets it to 0, as in JavaScript.
- **Do not replace `Searcher` by `RegExp.matchesFrom`** of `base/common/reg_exp.dart`. After an empty match `Searcher` steps over a surrogate pair also without the flag `u`, and it stops at a match that reaches the end of the text.
- **A stored `RegExp` has the flag `g` upstream.** Every pattern of Dart can be searched from any place, so that `SearchData` does not check it.
- **`TextModelSearch` is a class with the model in it,** and its functions are methods. It takes any `ITextModel`, not only the class `TextModel`, so that the two files do not import each other. So does `EditStack`.
- **Whether casing makes a difference is asked with `\p{Changes_When_Casemapped}`.** Upstream compares `toLowerCase` with `toUpperCase` of the text, and searches without a pattern when they are equal. On the Dart VM they are also equal for 987 letters that have a case, so that a search for the Georgian `ა` without matching case would miss `Ა`. The property gives what JavaScript gives, compared for all characters with Node 26.5.
- **Positions and ranges have to be in the text.** All callers are in `textModel.ts`, which validates them first.
- **`Searcher` is made once for each search,** upstream once for each line, and the backward search makes a `FindMatch` only for the last match of a line.
- **The backward search over several lines gives the last of the first 9990 matches,** as upstream, also when there are more before the start.
- **A single character is found by a loop on the VM,** not by the regular expression, which takes about ten times as long for it there. The loop knows the forms of upstream's expression with the flags `i` and `u`: `k` also finds U+212A and `s` U+017F. For letters outside of ASCII there is a list of those with two forms, with all of Vietnamese; other letters with case and half of a surrogate pair go to the expression. A character above U+00FF is first looked for with the expression, which knows at once that a text with one byte for each character does not have it. Both ways were compared on 2026-12-25 for each of the 65536 code units as the pattern, with and without case. With dart2js the expression stays.
- **A `RegExp` of the SDK is slower on the VM than in Node, so a search that can do without one should do without one.** Measured alone, without code of the port, on a text of 2000 statements and on a busy machine, so the numbers are rough: `\w+x` takes 9 times as long, `"[^"]*"` 16, `[a-z]+Q` without a match 14, `compute\(\d+` 7. JIT and AOT are alike, and dart2js is level with Node. A plain literal without a match, `zzz`, is level too. `String.indexOf` takes about 5 times as long. The search makes no more steps than upstream. In a search through the text model it is 4 to 11 times as long, see speed.md. Decided by the owner on 2026-12-24: the search stays as it is for now. Whoever ports syntax coloring measures first and designs it for speed from the start, with an engine of our own if the numbers justify it.

## Undo stack: `editStack.ts`

- **`EditStackElement` is a sealed class** with the members that upstream's two classes share, in the place of their union and of `isEditStackElement`: `element is EditStackElement`.
- **`setModel` takes a model, and `releaseModel` a resource.** Upstream's `setModel` takes both. With a resource the element lets go of the model and keeps only its address.
- **Nothing is appended to an element after `undo`, `redo` or `heapSize`,** as upstream, because they turn its changes into bytes. `open` turns them back.
- **A state of the cursors that was null is an empty list after that,** as upstream. So `applyUndo` and `applyRedo` get an empty list, not null.
- **Typed text is kept in parts and joined when somebody reads the change.** Upstream joins it with each key, which V8 does without copying. `SingleModelEditStackData._appendTyped` takes an edit only if it replaces the end of what the last change has inserted, or adds to it; that covers typing, an input method and deleting backwards. All other edits go through `compressConsecutiveTextChanges`, and so does one that follows a first edit in several places, which may have changes without effect. The scenario `typing` compares the result with upstream after edits, undo and redo at random.
- **An undo can fail next to half of a surrogate pair,** as in upstream. A place behind such a half moves in front of it, so that two changes of one element can overlap when they are undone together. Both then report the error and forget the history of the file.
- **The numbers are written with `ByteData`** instead of the functions of `buffer.ts`, big endian as there. The scenario `editStack` compares the bytes.

## Text model: `textModel.ts`

What to watch out for in `TextModel`:

- **The order in the constructor.** Upstream makes the brackets first, then the colors, the tokens and the fonts, because the tokens get the brackets and the fonts get the tokens. `TextModel` keeps this order. A part may not read in its constructor what the model sets after it.
- **The order of the events.** With a new text: tokens, brackets, fonts, view models, listeners. With new options: brackets, listeners. On `dispose` the tokens go before the model counts as disposed of, all others after it.
- **Which query asks which provider.** `getLinesDecorations`, `getDecorationsInRange` and `getAllDecorations` ask both after the trees, first the colors and then the fonts. `getCustomLineHeightsDecorations` and `getCustomLineHeightsDecorationsInRange` ask only the one for fonts. The others ask none, also not `getFontDecorationsInRange`.
- **What a provider changes** makes `onDidChangeDecorations` fire, deferred as for a change of a decoration; that for fonts also tells the heights and the fonts of lines. `hasListeners` of the model does not ask the providers.

Where upstream's structure is slow in Dart, so that the port needs its own. Measured, VM against Node, with the numbers in [speed.md](speed.md):

- **Expressions.** To find the brackets of a line takes 2.7 times as long, because upstream makes one expression of all brackets of a language. Most brackets are one or two signs, which a loop over the code units finds. Only brackets with letters, such as `begin`, need the borders of words, and all of them are found without regard to case. The tree of brackets has this loop; `RichEditBrackets`, for a text without a tree, still has the expression. The word at a position takes 3 times as long for the same reason, but its expression comes from the language.
- **The parser of brackets** takes 1.3 times as long in a text of 100 lines, also on the web, and about as long as upstream in 10000 lines.

Only read in the code of upstream, so measure before and after:

- **The language at a position** makes the tokens of the line, with its text. While no line has a token of another language, it is the language of the text.
- **The level of each kind of bracket** is in a map with the text of the bracket as its key. The brackets have small numbers already, `DenseKeyProvider`, so that a list does.
- **The indentation for the guides** is computed from a copy of each line, and with blank lines the search goes up and down until it finds text. The text buffer can count the spaces without making the line. That needs a new member of the buffer.
- **The first tree of brackets reads the whole text as one string.** On the VM that is a copy of the file, except of one in a single piece. Reading it line by line or piece by piece copies less at once.

The colors of brackets, `colorizedBracketPairsDecorationProvider.ts`:

- **The provider keeps no options.** It reads the options of the model when it is asked, and the model listens to the brackets itself. Upstream keeps a copy of the options, which it renews after it has told that the decorations change. So there a listener that reads the decorations at once still gets the old colors, and one that disposes of the model makes `updateOptions` throw. The view reads later, so nobody sees this in VS Code.
- **`getAllDecorations` includes the brackets of the last line.** Upstream asks for the text up to the first column of that line and leaves out what is behind. In `src/vs/editor` only tests call it. The workbench of VS Code 1.151.1 calls it in two places, and both pick out their own decorations. It is also part of the interface of Monaco for applications, `monaco.d.ts`: an application that asks for all decorations gets those brackets too.
- **There are 31 options of decorations, made once,** one for each class name. Upstream makes new ones for each bracket and each query. The id is made when somebody reads it.
- **The first query makes the tree of the brackets and tells of it,** as upstream. So `onDidChangeDecorations` fires once inside of a query, when the colors are on. Here that comes before the query reads anything, also the number of lines. Upstream reads the other decorations first, and when a listener edits the text then, the answer has these in the wrong places beside the brackets in the right ones.
- **A change of the options only tells of the decorations when somebody has asked for brackets before,** as upstream, where nothing else draws anew either: `viewModelImpl.ts` only does so for another tab size. A view should therefore draw anew on `onDidChangeOptions` itself.
- **There are 30 class names for levels,** as upstream, whose comment calls it a multiple of all numbers from 1 to 6. It is none of 4: with four visible colors the 31st level has the color of the first, not the third.

Differences from upstream:

- **The services are parameters of the constructor.** Of `ILanguageService` the model only calls `requestRichLanguageFeatures` and reads `languageIdCodec`. The instantiation service only makes the part for the tokens and falls away.
- **`onBeforeAttached` and `onBeforeDetached` do not throw on a model that was disposed of.** Upstream throws an `Error`, because the part for the tokens is gone. A listener that disposes of the model while an editor comes or leaves is enough for that. The view of such a model asks for nothing. Agreed with the coordinator on 2026-12-24 for `onBeforeDetached`.
- **The source of the text is always an `ITextBufferFactory`.** For a text it is `createTextBufferFactory(text)`.
- **The constructor takes the name of a language, not an `ILanguageSelection`.** To follow a selection from the start, create the model with its language and call `setLanguageSelection`.
- **`edit` passes its `reason` on.** Upstream has the option and forgets it, so that the event always says `unknown`. Agreed with the coordinator on 2026-12-24; only code that reads the reason of an event can see it.
- **A search in an empty list of ranges finds nothing.** Upstream throws a `TypeError`. `findNextMatch` also leaves out a search of upstream whose result is not used.
- **A view model that is registered while the others hear of a change does not hear of that change.** It was made with the text after it. Upstream tells it, because a JavaScript `Set` also visits what is added during the loop. There `ViewModelLinesFromProjectedModel` drops such an event by its version, but `ViewModelLinesFromModelAsIs`, for a file that is too large for tokens, does not, and the layout then counts the inserted or deleted lines twice. One that is unregistered meanwhile hears nothing in both. Agreed with the coordinator on 2026-12-24.
- **The event of the content is fired without the raw one.** Upstream has both in one object, and at the end of an undo sets the selections in the raw one again, which nobody reads any more: the view models get it before.
- **`onDidChangeDecorations` is asked for once for each edit**, not once for each change in it. It is deferred to the end anyway, so that the listeners hear it once in both.
- **A line and a column are integers.** `NaN`, fractions and `undefined`, for which upstream has five tests, do not compile. Those have rows in `excused_tests.tsv`.

- **A decoration whose options move it to another tree stays where it is in the text.** That happens when it gets or loses a color in the overview ruler, or injected text; other options leave it in its place of the tree, on which the order of equal ranges depends. Upstream's `delete` leaves the offsets relative to the nodes above, and `insert` takes them from the start of the text, so that after an edit the decoration can jump. A user sees it in Find with more than 1000 matches, where the current match goes to another tree and with fewer it does not. In VS Code 1.151.1, with 30 insertions while Find was open and then 20 jumps to the next match with one typed character after each, the highlight of the current match was missing after 4 of 20 jumps with 1500 matches, and after none with 900, or with 1500 when all edits were made before Find was opened. The selection still shows the match. Agreed with the owner's rule of 2026-12-23. In the scenario `textModel` upstream gets the rule of the port for this case: that acted in 901 of 20000 inputs, of which 816 would differ without it, and changed nothing in the others. So the comparison proves nothing about this case; a test in `text_model_decorations_test.dart` does.
- **A query gives a `ModelDecoration` with the range and the options of that time.** Upstream gives the node of the tree, whose range changes with the text.
- **A `deltaDecorations` inside of another one tells `onUnexpectedError` only.** Upstream also writes a warning to the console. Both do what was asked.
- **`onlyMinimapDecorations` of `getDecorationsInRange` only leaves out the colors of brackets,** as upstream. The minimap leaves out the others that it does not render itself. The parameter `onlyMarginDecorations` of `getLinesDecorations` falls away: nothing passes it.
- **After `dispose` a decoration still has a range,** one in the empty text. Upstream throws for some of them.

What to know:

- **The line numbers stay affected.** From the first decoration with a `lineNumberClassName` on, each `onDidChangeDecorations` says `affectsLineNumber`, as upstream, which never sets the flag back. To set it back would need more: an edit moves such a decoration without saying so, and the view would keep the old line numbers.
- **Of the changes with one `key` the last one counts,** for the height and the font of a line. The keys keep the order in which they came first.
- **Font, height and injected text of a decoration are told before `onDidChangeDecorations`,** in this order: the injected text to the view models, the heights, the fonts. An edit that moves such a decoration tells nothing about it.
- **The order of an edit** is: the version, the view models with the raw event, all of them again with `emitContentChangeEvent`, and at the end of the outermost edit `onDidChangeContent` and `onDidChangeDecorations`. An undo tells the view models before it sets the line ending and the alternative version. `setValue` and `setEol` are not deferred. A listener that throws stops nobody else. The scenario compares all of this, also with listeners that throw, edit, undo or dispose of the model.
- **`findMatches` finds 999 matches** if it is given no limit. `TextModelSearch.findMatches` always gets one. The constant of the same name in `textModelSearch.ts` is only for the search backward over several lines, which takes ten times as many, 9990.
- **`TextModel` is an `ITokenizerSource` through `ITextModel`.** The tokens it gives may end before the text of a line; the tokenizer of the brackets can take that.
- **What a line of code costs with a long line** is in [languages.md](languages.md), "What to look for". `textModelSearch.ts` goes from match to match too, but cuts the text only once before.

## Text and edits of a text model

`textModelText.ts`, `textModelStringEdit.ts` and `core/text/getPositionOffsetTransformerFromTextModel.ts`

- **The functions are members of what they take:** `changes.toStringEdit()` for `offsetEditFromContentChanges`, and `model.positionOffsetTransformer`.
- **Three functions of `textModelStringEdit.ts` are left out,** because nothing in VS Code calls them: `offsetEditToEditOperations`, `offsetEditFromLineRangeMapping` and `linesLengthEditFromModelContentChange`. The last one is also wrong for more than one change: after a change that adds or removes lines it counts the lines of the next one from the wrong place. For a change in line 1 that adds a line and one in line 10 it gives `[8, 9)` for the second, where `[9, 10)` is right.

## Types of the text model

`model.ts`, `textModelEvents.ts`, `textModelEditSource.ts`, `textModelBracketPairs.ts`, `model/decorationProvider.ts` and `model/tokens/annotations.ts`

- **A caller creates a `ModelDecorationOptions` at once.** Upstream's text model takes any object with the options and turns it into that class, which cleans the names of classes and drops empty ones. Here its constructor does the same, so that `register`, `createDynamic` and `ModelDecorationInjectedTextOptions` are left out.
- **The options of the two decoration providers are cleaned too.** Upstream's providers for the colors of brackets and for the fonts of tokens hand out plain objects. Their names of classes are valid already; the limit of 300 for `lineHeight` is new for the second one.
- **`affectsFont` can be given,** because the provider for the fonts of tokens sets it without an option of a font. Upstream's text model ignores it in the options that it gets, and only looks at those of the font. No upstream test expects that: `inlineDecorations.test.ts` gives the flag to the computer of the decorations, and `viewModelDecorations.test.ts` compares two view models of one text model.
- **A decoration provider always gets an `ownerId`.** `TextModel` passes one in every call. Upstream's provider for the colors of brackets returns nothing without one, but all brackets for 0.
- **The tooltip of a line decoration is the text as it was given.** Upstream encodes it for HTML in the constructor, because `linesDecorations.ts` writes it into HTML. A view that writes HTML has to encode it itself.
- **A color of a decoration is a `DecorationColor`,** one of the theme or a fixed one. Upstream takes a `ThemeColor` or a text in CSS, for which there is `EditorColor.parse`. An empty text is null. `getColor` asks the theme each time and keeps nothing, so that there is no color to forget when the theme changes: `invalidateCachedColor` and its caller in `viewModelImpl.ts` fall away. The theme keeps its results, see platform.md. Upstream's minimap only reads hexadecimal texts and takes red for any other, such as `blue`, which `EditorColor.parse` knows. A decoration without a color has none in the minimap of the port; upstream reads the empty text as red. Its only decorations of that kind are the headers of sections, whose color the minimap does not ask for.
- **A list of messages takes the place of one message or a list,** and a flag that upstream leaves undefined or null is false.
- **`SingleEditOperation` has the members of `IIdentifiedSingleEditOperation` too,** because upstream passes the plain edit where the other is asked for.
- **`IndentSize.tabSize` is upstream's text `'tabSize'`.** `TextModelResolvedOptions` keeps the size as it was given, which also says whether it follows the tab.
- **`findMatches` has no flag for the editable range,** which `TextModel` does not look at.
- **The defaults of the optional parameters are not in the interfaces,** `ITextModel`, `IBracketPairsTextModelPart`, `IDecorationProvider` and `IGlyphMarginLanesModel`, only in their comments; [style.md](style.md) says why. The classes that implement them have to set them and need a test for each: false for a flag, and in `TextModel` 0 for an owner and `.textDefined` for the end of a line. `textModel.ts`, `bracketPairsImpl.ts` and `piece_tree_text_buffer.dart` have the same values; the two decoration providers and `glyphLanesModel.ts` take a missing flag for false without declaring it.
- **`setValue` and `setLanguage` are two methods each,** the second one for a snapshot and for an `ILanguageSelection`.
- **`matchBracket` returns the two ranges without names.** With a tree of brackets the opening one is first, without it the one at the position.
- **`ModelRawChange` is a sealed class** instead of `RawContentChangedType`: `containsEvent<ModelRawFlush>()`. The two events that a view model gets have a sealed class in common.
- **`ModelLineHeightChangedEvent.affects` only takes a range.** For a position, `Range.fromPositions(position)` gives the same.
- **`LineHeightChangingDecoration.toKey` and that of `LineFontChangingDecoration` are the getter `key`.** The two have no `==`: `SetWithKey` keeps the last one of those with one key, a `Set` of Dart the first. Upstream also puts them into an ordinary `Set`, which keeps all.
- **The metadata of a `TextModelEditSource` is a map,** not a sealed class for each source, because `toKey` goes through all properties by name and level. A property without a value that the filter asks for is written as `null`, upstream as `undefined`.
- **What only the workbench sends to a worker or to extensions is left out:** `serialize` and `deserialize` of `AnnotationsUpdate`, the two functions for the options of a font, and `ISerializedModelContentChangedEvent`. No file of the units in scope calls them, and an isolate sends objects as they are.
- **An `AnnotatedString` copies the list it is made from.** Upstream changes that list.
- **An empty annotation takes the one before it along** when a range starts there, as upstream. If there is none before it, upstream counts from the end of the list and replaces the wrong annotations; here only the empty one is taken. `applyEdit` drops annotations that become empty, so that only a caller can set one.

## Tree of brackets

`model/bracketPairsTextModelPart/bracketPairsTree`

- **`Length` is an extension type** with the number of upstream in it, and its functions are the methods, with the names of `TextLength`. The upper half of the number is the line and the lower half the column, 26 bits each. The operators for bits would lose the upper half on the web, so that it uses `~/` and `*`; `%` is slow on the web for such large numbers.
- **`lengthOfRange` and `lengthOfStringObj` are left out.** They give a `TextLength`: `TextLength.ofRange(range)` does the first, and `Length.ofString(text).toTextLength()` the second, which nothing calls. `TextLength.ofText` differs from it for a single `\r`. Nothing calls `lengthHash` either; a `Length` has a `hashCode`. `lengthGetColumnCountIfZeroLineCount` is `columnCount`, which is the same for a length without lines. All callers have one.
- **`SmallImmutableSet` is a set of numbers**, not of any type with a provider of keys. All sets of upstream have the ids of brackets, which are numbers already. `DenseKeyProvider` still gives numbers to other values.
- **`SmallImmutableSet` has no cache** of the sets with up to 7 elements. `merge` returns one of the two sets when it has all elements and all are below 32, so that a merge seldom makes a new set, which is a small object. Only a long text with closing brackets of different kinds that nothing opens gets one for each list.
- **The kinds of nodes are sealed classes**, so that `AstNodeKind` is left out. An immutable list is one with a flag, not a subclass of the mutable one: the `toMutable` of upstream's two subclasses and their `throwIfImmutable` do nothing else.
- **`computeMinIndentation` returns `kMaxSafeInteger`** when no line counts, as upstream.
- **A `Token` of `tokenizer.ts` is a sealed class** with one subclass for each kind. Its node has the length and the ids of the brackets.
- **`read` of `TextBufferTokenizer` goes on after `peek`.** Upstream keeps the token that was peeked, and without another `peek` it returns the same one again and again. The parser peeks before each token that it reads.
- **Text behind the last token of the last line is a text for the tokenizer**, as on any other line. Upstream returns a text of length 0 there and does not move, so that the parser collects such texts for ever: VS Code 1.151.1 froze with a last line that had lost its tokens. [tokens.md](tokens.md) says how that happens there and why the line keeps a token here. But a line of the port can still have tokens that end before its text, until the tokenizer comes to it. The scenarios of the text model give upstream this rule, which fewer than 1 of 1000 inputs need; for them they prove nothing, and `tokenizer_test.dart` has the test.
- **`getText`, `getValue` and `length` of the tokenizers are left out**, because nothing asks for them, and so are the counters `nodesConstructed` and `nodesReused` of the parser.
- **A bracket with upper case letters in the configuration has no token**, as upstream, which looks for the text in lower case. `TextBufferTokenizer` takes the rest of the token of the line as text then. For `FastTokenizer` the bracket is a text too; upstream puts `undefined` in the place of the token, and its parser ends the tree there.
- **Brackets of signs only are found without a regular expression**, in `BracketTokens.getTokenAt`, because those of the VM are slow. A bracket with a letter, a digit, a space or something outside of ASCII still needs the expression, for the borders of words and for upper case.
- **With an expression the tokenizer looks in a part of the line first**, with `findFirstBracket` of `rich_edit_brackets.dart`; [languages.md](languages.md) says why.
- **`ITextModel` implements `ITokenizerSource`**, and its part for the tokens `ILineTokensSource`, the unnamed type of upstream's `tokenization`.

## Decided for the units that are not ported yet

An entry moves to the section of its unit when that is ported.

`model/tokens`:

- **Tree-sitter comes later.** Its units stay `todo`, and `tokenizationTextModelPart.ts` is partial because of them. The constructor of `TokenizationTextModelPart` has the place where upstream chooses between the two ways to get tokens. The choice needs a field `_tokens` that can change with the language, the events of the backend of now, and the observables of `AttachedViews`.

`config/editorOptions.ts`:

- **`allowedCharacters` and `allowedLocales` are compared with `MapEquality`**, because a map of Dart has no `==` for its content.

## Brackets and guides of a text model: `bracketPairsTree.ts`, `bracketPairsImpl.ts`, `guidesTextModelPart.ts`

- **`BracketPairsTree` calls a function when the brackets change**, and has nothing to dispose of. Upstream has an emitter with one listener, and a store for both.
- **The pairs and brackets are shown down to 200 levels,** as upstream. The parser nests at most 150, but it takes whole parts of the tree of before an edit, so that edits nest more. The walks to the bracket after a position and to the indentation of a pair have no limit and are recursive, as in upstream. In a test with edits of 100 levels each they overflowed the stack of the VM at about 9000 and 16000 levels, and those of upstream in Node at about 7000 and 12000. The walk to the bracket before a position has a stack of its own and no such limit; upstream's ended at about 5000.
- **The search without a tree goes over parts of a line in one language**, which `_visitSectionsAfter` and `_visitSectionsBefore` find for all five searches. Upstream has that loop in each of them. It is for a text with more than 5 million characters. `maxLengthForTree` sets another limit, only for the tests and the scenario.
- **A search that takes too long ends with an exception** of the file, which never leaves it. Upstream hands a special object through all functions. The clock is a `Stopwatch`, so that a change of the time of the system does not matter. As upstream it is only read with each hundredth bracket. The port counts all brackets of a question together. Upstream starts again at 0 with each search inside of it, for the partner of a bracket, so that the port can stop sooner once the time is over.
- **Without a tree, the text behind the last token of a line** belongs to that token when the search goes back, as upstream. When it goes on from a position there, the port finds nothing in that line until it is tokenized again, and continues with the next line. Upstream asks for a range that ends before it starts, finds brackets before the position, and can go on for ever. The scenario `textModelBrackets` gives upstream this rule, which about 1 of 3000 inputs need.
- **A bracket behind half of a surrogate pair is found without a tree,** such as the `{` of `\ud83d{a}`. Upstream asks the model for its text, which makes the range larger there, and does not know the bracket.
- **`findEnclosingBrackets` without a tree** also looks at the count after an opening bracket, as upstream: after the unmatched `)` of `) ) (` it is still -1 for the `(`, when the first one had no partner.
- **A wrong line number for a guide throws a `BugIndicatingError`**, as in the text model. In `getLinesIndentGuides` upstream throws an `Error`. For a last line before the first one it throws a `RangeError`, and the port gives an empty list.
- **`_IndentLevels` finds the lines with text around a blank line** for all three searches of the guides. Upstream has that code three times.
- **The active guide goes in one direction and then in the other.** Upstream goes in both at once, with flags for what is done. The line before and the line behind count even when they are outside of the range that was asked for, as upstream.
- **A column that is not there is null**, not -1.
- **The last line that is asked for has the guide of a pair that ends below it.** Upstream leaves it out, unless there is text before the closing bracket. When one more line is asked for, the same line has the guide, so this is an oversight. A user sees it, and the owner agreed to the difference on 2026-12-24. Nothing else about the guides changes: a pair that ends in the last line keeps the rule of upstream, and so do horizontal guides.
  - Seen in VS Code 1.151.1 with `editor.guides.bracketPairs`: the first line of a folded region has no guide of the pairs around it, and neither has any visible part of a wrapped line that goes on below the window. The guides of the indentation take their place, in another color. As controls, the same text unfolded and the same line without wrapping have all their guides. With `editor.guides.indentation: false` it was not run; from the code, nothing would be drawn there.
  - Both cases come from `viewModelLines.ts`, which asks for each group of visible lines on its own. **Whoever ports it in stage 5 adds a test for each of them.**
  - The scenarios `textModelBrackets` and `textModel` give upstream this rule. It concerns about 1 of 50 and 1 of 120 inputs, and there it only added vertical guides.
- **`fixBrackets.ts` is not ported.** Its only caller is `provideInlineCompletions.ts`, and AI features are out of scope.
