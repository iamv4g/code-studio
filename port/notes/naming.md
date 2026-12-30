# Naming

Names follow upstream, except:

- **A static that takes an object of its class becomes a method of the object**, and when upstream has both, only the method remains: `Range.containsPosition(range, position)` is `range.containsPosition(position)`. Dart does not allow a static and an instance member with one name. Where the object may be null, the caller decides. Agreed with the owner on 2026-12-23; the suffix `Of` of before is gone.
- **Where the two cannot be one, the static gets a name that says what it does:** `LineRange.join(list)` becomes `joinAll`. Other examples are `RangeMapping.join`, `EditorCommand.runEditorCommand` and `ReplacePiece.staticValue`. A named constructor clashes with an instance member in the same way.
- **`getX()` becomes the getter `x`.** `getLinesContent()` and `getLinesRawContent()` of the piece tree and the text buffer are exceptions: they collect the whole text again with every call, so that they stay methods. `value` and `lines` of an `AbstractText` do so only in some of its classes. `isDominatedByLongLines()` stays a method for the same reason: it goes through all lines. `isX()` keeps its name and becomes a getter.
- **`with` becomes `copyWith`.** It is a reserved word.
- **`toJSON` becomes `toJson`**, which `jsonEncode` calls.
- Files are in snake case.
- **Constants and enum members are in lower camel case**, as Dart's lints require: `RGBA8.Empty` is `Rgba8.empty`, `SelectionDirection.LTR` is `SelectionDirection.ltr`, `EDITOR_MODEL_DEFAULTS` is `kEditorModelDefaults`.
- **A constant of a file starts with `k`, as in Flutter:** `kMaxUint8`, or `_kMaxUint8` when it is private. A constant of a class and an enum member never do: the type already says where they belong, and `.crlf` stays short. `tools/check_port.dart` checks both. This holds for `packages/`; `tools/` and `parity/` are not ported code. Agreed with the owner on 2026-12-23.
- **A member with a leading underscore that other files use loses it:** `RGBA8._clamp` is `Rgba8.clamp`. In Dart it would be private to its file.
- `_...Brand` fields are left out: Dart types are nominal.
- **Only an interface starts with `I`.** `ITextModel` stays, `ISingleEditOperation` is the class `SingleEditOperation`. The rule and its check are in [the port's README](../README.md#interfaces). Agreed with the owner on 2026-12-23.
- **An abbreviation of three or more letters is written like a word:** `StringEOL` is `StringEol`, `RGBA8` is `Rgba8`. This holds for functions too: `countEol`. When the result is taken, choose another name: `Uri` belongs to `dart:core`, and `uri.ts` has both `URI` and `Uri`, so that `URI` is `ResourceUri`.
- **A class that `donaco.dart` exports gets another name when Flutter exports the same one,** because an application imports both: `Color` is `EditorColor`, `TextDirection` is `EditorTextDirection`, and `ColorScheme` is `EditorColorScheme`. `Rect` of `core/2d` keeps its name, since `donaco.dart` does not export it (see [core.md](core.md)). A color cannot stay hidden in the same way: the theme and the tokens show it to callers.
- **`CharCode`** has `upperA` for `A`, `lowerA` for `a` and `nul` for `Null`, which is a reserved word in lower case. Names with underscores are joined and keep the leading `u`: `U_Combining_Grave_Accent` is `uCombiningGraveAccent`, `UTF8_BOM` is `utf8Bom`.
- **`SymbolKind`** has `classType`, `enumType` and `nullType` for `Class`, `Enum` and `Null`, which are reserved words in lower case.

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
| `ISingleEditOperation` | `SingleEditOperation` |
| `EditOperation.insert(...)`, `delete`, `replace`, `replaceMove` | `SingleEditOperation.insert(...)`, `delete`, `replace`, `replaceMove` |
| `errorHandler.getUnexpectedErrorHandler()`, `setUnexpectedErrorHandler(f)` | `errorHandler.unexpectedErrorHandler`, also to assign |
| `isCancellationError(e)` | `e is CancellationError`, or `on CancellationError catch` |
| `canceled()` | `const CancellationError()` |
| `illegalArgument(name)`, `illegalState(name)` | `ArgumentError(...)`, `StateError(...)` |
| `new NotSupportedError()`, `new NotImplementedError()`, `new ReadonlyError(name)` | `UnsupportedError(...)`, `UnimplementedError(...)`, `UnsupportedError(...)` |
| `IOffsetRange` | `OffsetRange` |
| `OffsetRange.fromTo(start, end)` | `OffsetRange(start, end)` |
| `OffsetRange.addRange(range, sortedRanges)` | `range.addTo(sortedRanges)` |
| `Constants.MAX_UINT_8` and the others of `uint.ts` | `kMaxUint8` and so on, at the top of the file |
| `IDimension` | `Dimension` |
| `Point.equals(a, b)`, `Size2D.equals(a, b)` | `a == b` |
| `Rect.fromLeftTopRightBottom(...)` | `Rect(...)` |
| `rect.getLeftTop()` and the other corners, `getSize()` | `rect.leftTop`, `rect.size` |
| `rect.getHorizontalRange()`, `getVerticalRange()` | `rect.horizontalRange`, `rect.verticalRange`, each a `PixelRange` |
| `LineRange.subtract(a, b)` | `a.subtract(b)` |
| `LineRange.join(list)` | `LineRange.joinAll(list)` |
| `TextLength.lengthDiffNonNegative(start, end)` | `start.lengthDiffNonNegative(end)` |
| `a.compare(b)` of `TextLength` | `a.compareTo(b)` |
| `result.position` or `result.range` of `mapPosition` | A `switch` over `MappedPosition` and `MappedRange` |
| `findLastIdxMonotonous(array, f, start, end)` | `findLastIdxMonotonous(array, f, startIdx: start, endIdxEx: end)` |
| `Number.MAX_SAFE_INTEGER` | `kMaxSafeInteger` |
| `strings.compare(a, b)` | `a.compareTo(b)` |
| `strings.escapeRegExpCharacters(value)` | `RegExp.escape(value)` |
| `strings.format(value, a, b)` | `format(value, [a, b])` |
| `strings.equals(a, b, true)` | `equals(a, b, ignoreCase: true)` |
| `createRegExp(s, isRegex, { matchCase, ... })` | `createRegExp(s, isRegex: ..., matchCase: ...)` |
| `iterator.setOffset(offset)`, `iterator.eol()` | `iterator.offset = offset`, `iterator.eol` |
| `getCharContainingOffset(...)`, a pair | A record with `startOffset` and `endOffset` |
| `AmbiguousCharacters.getInstance(locales)`, `getLocales()` | `AmbiguousCharacters.forLocales(locales)`, `AmbiguousCharacters.locales` |
| `InvisibleCharacters.isInvisibleCharacter(x)`, `containsInvisibleCharacter`, `codePoints` | `isInvisibleCharacter(x)`, `containsInvisibleCharacter`, `invisibleCodePoints` at the top of `strings.dart` |
| `UNUSUAL_LINE_TERMINATORS`, `UTF8_BOM_CHARACTER`, `noBreakWhitespace` | `unusualLineTerminators`, `utf8BomCharacter`, `kNoBreakWhitespace` |
| `CursorColumns.visibleColumnFromColumn(...)` and the others | Functions of `cursor_columns.dart` |
| `assert(condition, messageOrError)` | `assertThat(condition, message: ...)` or `assertThat(condition, error: ...)` |
| `edit.equals(other)`, `replacement.equals(other)` | `edit == other`, `replacement == other` |
| `StringEdit.create(list)` and the other `create` with a list | `StringEdit(list)` |
| `Edit.empty`, `ArrayEdit.empty`, `AnnotatedStringEdit.empty` | `Edit.empty()` and so on, because they are generic. `StringEdit.empty` and `LengthEdit.empty` stay |
| `StringEdit.compose(edits)`, `LengthEdit.compose(edits)`, `AnnotatedStringEdit.compose(edits)` | `composeAll(edits)` |
| `BaseStringEdit.composeOrUndefined(edits)` | `BaseStringEdit.composeOrNull(edits)` |
| `BaseStringEdit.trySwap(e1, e2)` | `e1.trySwap(e2)` |
| `applyToOffsetOrUndefined`, `applyToOffsetRangeOrUndefined` | `applyToOffsetOrNull`, `applyToOffsetRangeOrNull` |
| `StringReplacement.replace(range, text)` | `StringReplacement(range, text)` |
| `normalizeEOL(eol)` | `normalizeEol(eol)` |
| `textEdit.toString(text)` with a text | `textEdit.toStringOn(text)` |
| `text.getTransformer()`, `getValue()`, `getLines()` | `text.transformer`, `text.value`, `text.lines` |
| `new StringBuilder(capacity)`, `appendString(s)`, `appendCharCode(c)`, `appendASCIICharCode(c)`, `reset()`, `build()` | `StringBuffer()`, `write(s)`, `writeCharCode(c)`, `writeCharCode(c)`, `clear()`, `toString()` |
| `lineEdit.getNewLineRanges()` | `lineEdit.newLineRanges` |
| `change.writeSize()` | `change.writeSize` |
| `TextChange.read(b, offset, dest)` | `TextChange.read(b, offset)`, a record with `change` and `end` |
| `IWordAtPosition`, `IGetWordAtTextConfig`, `IntlWordSegmentData` | `WordAtPosition`, `GetWordAtTextConfig`, `WordSegment` |
| `USUAL_WORD_SEPARATORS`, `DEFAULT_WORD_REGEXP` | `kUsualWordSeparators`, `kDefaultWordRegExp` |
| `getMapForWordSeparators(separators, locales)` | `WordCharacterClassifier.forSeparators(separators, locales)` |
| `tree.getEOL()`, `setEOL(eol)`, `getLength()`, `getLineCount()` | `tree.eol`, `setEol(eol)`, `length`, `lineCount` |
| `tree.equal(other)` | `tree.hasSameTextAs(other)` |
| `tree.root`, `rbInsertRight(tree, node, piece)`, `rbDelete(tree, node)` | `tree.tree.root`, `tree.tree.insertRight(node, piece)`, `tree.tree.delete(node)` |
| `tree.iterate(node, callback)` | `for (final node in tree.tree.nodes)` |
| `node.size_left`, `node.lf_left`, `piece.lineFeedCnt` | `node.sizeLeft`, `node.lineFeedsLeft`, `piece.lineFeedCount` |
| `leftest(node)`, `righttest(node)`, `node.next()`, `node.prev()`, `SENTINEL` | `node.leftmost`, `node.rightmost`, `node.next`, `node.prev`, `kSentinel` |
| `StringBuffer` of `pieceTreeBase.ts` | `TextChunk`, because `dart:core` has a `StringBuffer` |
| `buffer.getBOM()`, `mightContainRTL()`, `mightContainNonBasicASCII()`, `getPieceTree()` | `buffer.bom`, `mightContainRtl`, `mightContainNonBasicAscii`, `pieceTree` |
| `buffer.createSnapshot(preserveBOM)` | `buffer.createSnapshot(preserveBom: ...)` |
| `buffer.applyEdits(edits, recordTrimAutoWhitespace, computeUndoEdits)` | `buffer.applyEdits(edits, recordTrimAutoWhitespace: ..., computeUndoEdits: ...)` |
| `ISingleEditOperationIdentifier`, `IValidEditOperation`, `IInternalModelContentChange` | `SingleEditOperationIdentifier`, `ValidEditOperation`, `InternalModelContentChange` |
| `operation._isTracked` | `operation.isTracked` |
| `PieceTreeTextBuffer._getInverseEditRanges`, `_toSingleEditOperation` | `getInverseEditRanges`, `toSingleEditOperation`, for tests only |
| `dispose(x)`, `dispose(list)` | `x?.dispose()`, `list.disposeAll()` |
| `this._register(x)`, `this._store` in a subclass of `Disposable` | `registerDisposable(x)`, `store` |
| `Disposable.None` | `Disposable.none` |
| `isDisposable(x)` | `x is IDisposable` |
| `combinedDisposable(a, b)` | `combinedDisposable([a, b])` |
| `map.set(key, value, true)` of a `DisposableMap` | `map.set(key, value, skipDisposeOnOverwrite: true)` |
| `for (const [key, value] of disposableMap)` | `for (final MapEntry(:key, :value) in disposableMap.entries)` |
| `collection.acquire(key, a, b)` | `collection.acquire(key, (a, b))` |
| `tracker.computeLeakingDisposables(10)` | `tracker.computeLeakingDisposables(maxReported: 10)` |
| `MetadataConsts.LANGUAGEID_MASK`, `SEMANTIC_USE_BOLD`, `FOREGROUND_OFFSET` and the others | `kLanguageIdMask`, `kSemanticUseBold`, `kForegroundOffset` and so on |
| `LanguageId.Null` | `LanguageId.nullLanguage` |
| `TokenMetadata.getForeground(metadata)` and the others | `metadata.foreground` of a `TokenMetadata`, which `getMetadata` returns; `TokenMetadata(number).foreground` for a number from a list |
| `TokenMetadata.getClassNameFromMetadata(m)`, `getInlineStyleFromMetadata(m, colorMap)`, `getPresentationFromMetadata(m)` | `m.className`, `m.getInlineStyle(colorMap)`, `m.presentation` |
| `ITokenMetadata`, `TokenMetadata` of `tokenWithTextArray.ts` | `TokenMetadata` of `encoded_token_attributes.dart` |
| `fontStyle & FontStyle.Bold` as a condition | `fontStyle.contains(.bold)` |
| `LineTokens.createEmpty(text, codec)`, `createFromTextAndMetadata(data, codec)` | `LineTokens.empty(text, codec)`, `LineTokens.fromTextAndMetadata(data, codec)` |
| `tokens.getCount()`, `getLineContent()`, `getTextLength()` | `tokens.count`, `lineContent`, `textLength` |
| `TokenArray.create(list)`, `TokenWithTextArray.create(list)` | `TokenArray(list)`, `TokenWithTextArray(list)` |
| `ContiguousTokensEditing.delete`, `deleteBeginning`, `deleteEnding`, `append`, `insert` | `deleteLineTokens`, `deleteLineTokensBeginning`, `deleteLineTokensEnding`, `joinLineTokens`, `insertIntoLineTokens` |
| `EMPTY_LINE_TOKENS`, `toUint32Array(tokens)` | `kEmptyLineTokens`, `tokens` itself |
| `ContiguousMultilineTokens.deserialize(buff, offset, result)` | `ContiguousMultilineTokens.deserialize(buff, offset)`, a record with `tokens` and `end` |
| `tokens.serializeSize()`, `getLineRange()` | `tokens.serializeSize`, `lineRange` |
| `SparseMultilineTokens.create(line, tokens)` | `SparseMultilineTokens(line, tokens)` |
| `const [a, b] = tokens.split(range)`, `getRange()`, `isEmpty()` | `final (:before, :after) = tokens.split(range)`, `range`, `isEmpty` |
| `tokenization.setSemanticTokens(tokens, isComplete)`, `getLanguageId()` | `tokenization.setSemanticTokens(tokens, isComplete: ...)`, `languageId` |
| `store.set(pieces, isComplete, textModel)`, `isComplete()` | `store.set(pieces, isComplete: ..., textModel: ...)`, `isComplete` |
| `store.setTokens(languageId, line, length, tokens, checkEquality)` | `store.setTokens(languageId, line, length, tokens)`, which always says whether the line changed |
| `store.setMultilineTokens(tokens, textModel).changes` | `store.setMultilineTokens(tokens, textModel)` |
| `CharacterPair`, `[open, close]` | `CharacterPair`, a record `(open: ..., close: ...)` |
| `lineComment: '//'` | `lineComment: LineCommentConfig(comment: '//')` |
| `__electricCharacterSupport: { docComment }` | `docComment` |
| `pair.findNeutralCharacter()` | `pair.neutralCharacter` |
| `createScopedLineTokens(context, offset)` | `ScopedLineTokens.atOffset(context, offset)` |
| `scope.getWordScope(languageConfigurationService)` | `scope.getWordScope(wordDefinition)`, with the word definition of `scope.languageId` |
| `support.getElectricCharacters()`, `getAutoClosingPairs()`, `getSurroundingPairs()` | `support.electricCharacters`, `autoClosingPairs`, `surroundingPairs` |
| `support.getAutoCloseBeforeSet(forQuotes)` | `support.getAutoCloseBeforeSet(forQuotes: ...)` |
| `metadata & IndentConsts.DECREASE_MASK` as a condition | `metadata.contains(.decrease)` of an `IndentMetadata` |
| `bracket.isOpeningBracket` | A `switch` over `OpeningBracketKind` and `ClosingBracketKind` |
| `closing.getOpeningBrackets()`, `config.getBracketRegExp({ global: true })` | `closing.openingBrackets`, `config.bracketRegExp` |
| `support.onEnter(autoIndent, previous, before, after)` | `support.onEnter(autoIndent, previousLineText: ..., beforeEnterText: ..., afterEnterText: ...)` |
| `BracketsUtils.findPrevBracketInRange(...)` and the others | `findPrevBracketInRange(...)` and so on, functions of the file |
| `toLength(lines, columns)`, `lengthZero`, `positionToLength(p)`, `lengthOfString(s)` | `Length(lines, columns)`, `Length.zero`, `Length.fromPosition(p)`, `Length.ofString(s)` |
| `lengthDiff(startLine, startColumn, endLine, endColumn)` | `Length.between(startLineCount: ..., ...)` |
| `lengthToObj(l)`, `lengthToPosition(l)`, `lengthsToRange(a, b)` | `l.toTextLength()`, `l.toPosition()`, `a.toRange(b)` |
| `lengthAdd(a, b)`, `sumLengths(items, f)`, `lengthMax(a, b)` | `a.add(b)`, `Length.sum(items, f)`, `Length.max(a, b)` |
| `lengthDiffNonNegative(a, b)`, `lengthEquals(a, b)`, `lengthCompare(a, b)`, `lengthIsZero(l)` | `a.lengthDiffNonNegative(b)`, `a == b`, `a.compareTo(b)`, `l.isZero` |
| `lengthLessThan`, `lengthLessThanEqual`, `lengthGreaterThanEqual` | `isLessThan`, `isLessThanOrEqualTo`, `isGreaterThanOrEqualTo` |
| `lengthGetLineCount(l)`, `lengthGetColumnCountIfZeroLineCount(l)` | `l.lineCount`, `l.columnCount` |
| `SmallImmutableSet.getEmpty()`, `a.equals(b)` | `SmallImmutableSet.empty`, `a == b` |
| `set.add(value, provider)`, `set.has(value, provider)` | `set.add(provider.getKey(value))`, `set.has(provider.getKey(value))`; for ids of brackets `set.add(id)` |
| `provider.keys()` | `provider.values` |
| `node.kind === AstNodeKind.List` | `node is ListAstNode`, or a `switch` over the node |
| `PairAstNode.create(...)`, `BracketAstNode.create(...)`, `ListAstNode.create(items, immutable)`, `getEmpty()` | `PairAstNode(...)`, `BracketAstNode(...)`, `ListAstNode(items, immutable: ...)`, `ListAstNode.empty()` |
| `concat23TreesOfSameHeight(items, createImmutableLists)` | `concat23TreesOfSameHeight(items, createImmutableLists: ...)` |
| `model.getOptions()`, `getVersionId()`, `getLanguageId()`, `getEOL()`, `getFullModelRange()`, `isDisposed()`, `canUndo()` | `model.options`, `versionId`, `languageId`, `eol`, `fullModelRange`, `isDisposed`, `canUndo` |
| `model.getValue(eol, preserveBOM)`, `getValueLength(eol, preserveBOM)` | `model.getValue(eol: ..., preserveBom: ...)`, `getValueLength(...)` |
| `model.setValue(snapshot)`, `setLanguage(selection, source)` | `model.setValueFromSnapshot(snapshot)`, `setLanguageSelection(selection, source)` |
| `model.findMatches(text, scope, isRegex, matchCase, wordSeparators, captureMatches, limit)` | `model.findMatches(text, searchScope: ..., isRegex: ..., ...)` |
| `model.getDecorationsInRange(range, ownerId, filterOutValidation, ...)` and the others | `model.getDecorationsInRange(range, ownerId: ..., ...)` |
| `model._setTrackedRange`, `_getTrackedRange`, `_applyUndo`, `_applyRedo` | `model.setTrackedRange`, `getTrackedRange`, `applyUndo`, `applyRedo` |
| `model.deltaDecorations(oldIds, decorations, ownerId)`, `changeDecorations(callback, ownerId)` | `model.deltaDecorations(oldIds, decorations, ownerId: ...)`, `changeDecorations(callback, ownerId: ...)` |
| `new TextModelText(model)`, `getPositionOffsetTransformerFromTextModel(model)`, `offsetEditFromContentChanges(changes)` | `TextModelText(model)`, `model.positionOffsetTransformer`, `changes.toStringEdit()` |
| `model.updateOptions({ tabSize })`, `edit(edit, { reason })` | `model.updateOptions(tabSize: ...)`, `edit(edit, reason: ...)` |
| `isITextModel(x)`, `isITextSnapshot(x)` | `x is ITextModel`, `x is ITextSnapshot` |
| `ModelConstants.FIRST_LINE_DETECTION_LENGTH_LIMIT` | `kFirstLineDetectionLengthLimit` |
| `ModelDecorationOptions.register(options)`, `createDynamic(options)`, `EMPTY` | `ModelDecorationOptions(...)`, `ModelDecorationOptions.empty` |
| `TextDirection.RTL` | `EditorTextDirection.rtl` |
| `indentSize: 'tabSize'`, `options.originalIndentSize` | `indentSize: .tabSize`, `options.originalIndentSize`, an `IndentSize` |
| `EditSources.setValue()`, `EditSources.cursor({ kind: 'type', detailedSource })` and the others | `TextModelEditSource.setValue`, `TextModelEditSource.cursor(.type, detailedSource: ...)` |
| `source.getType()`, `source.props`, `isAiEdit(source)`, `isUserEdit(source)` | `source.type`, `source.metadata`, `source.isAiEdit`, `source.isUserEdit` |
| `change.changeType === RawContentChangedType.Flush` | `change is ModelRawFlush`, or a `switch` over the change |
| `event.containsEvent(RawContentChangedType.Flush)` | `event.containsEvent<ModelRawFlush>()` |
| `ModelRawContentChangedEvent.merge(a, b)` | `a.merge(b)` |
| `new LineInjectedText(ownerId, line, column, options, order)` | `LineInjectedText(ownerId: ..., lineNumber: ..., ...)` |
| `AnnotationsUpdate.create(annotations)`, `{ range, annotation: undefined }` | `AnnotationsUpdate(annotations)`, `Annotation(range, null)` |
| `event(listener)`, `event(this.f, this, store)` | `event.listen(listener)`, `store.add(event.listen(_f))` |
| `emitter.fire()` of an `Event<void>` | `emitter.fire(null)` |
| `emitter.hasListeners()` | `emitter.hasListeners` |
| `Event.None`, `Event.any(a, b)` | `Event.none`, `Event.any([a, b])` |
| `Event.once(event)`, `Event.filter(event, test, store)` | `event.once()`, `event.filter(test, store)` |
| `Event.debounce(event, merge, 50, true)` | `event.debounce(merge, delay: Duration(milliseconds: 50), leading: true)` |
| `Event.debounce(event, merge, MicrotaskDelay)` | `event.debounce(merge, delay: null)` |
| `Event.chain(event, $ => $.map(f))` | `event.chain((chain) => chain.map(f))` |
| `Event.runAndSubscribe(event, handler, initial)` | `event.runAndSubscribe(handler, initial)` |
| `new Emitter({ deliveryQueue: queue })`, `createEventDeliveryQueue()` | `Emitter(deliveryQueue: queue)`, `EventDeliveryQueue()` |
| `CancellationToken.None`, `CancellationToken.Cancelled` | `CancellationToken.none`, `CancellationToken.cancelled` |
| `list.size`, `list.isEmpty()` of a `LinkedList` | `list.length`, `list.isEmpty` |
| `URI.from({ scheme, path }, strict)` | `ResourceUri(scheme: scheme, path: path, strict: ...)` |
| `URI.parse(text, true)`, `URI.file(path)` | `ResourceUri.parse(text, strict: true)`, `ResourceUri.file(path)` |
| `URI.revive(data)`, `uri.toJSON()` | `ResourceUri.fromJson(map)`, `uri.toJson()` |
| `URI.isUri(x)` | `x is ResourceUri` |
| `uri.with({ path, query: null })` | `uri.copyWith(path: path, query: '')` |
| `uri.toString(true)` | `uri.toString(skipEncoding: true)` |
| `URI.joinPath(uri, a, b)` | `uri.joinPath([a, b])` |
| `uriToFsPath(uri, true)` | `uri.toFsPath(keepDriveLetterCasing: true)` |
| `posix.join(a, b)`, `win32.normalize(a)`, `join(a, b)` | `PathStyle.posix.join([a, b])`, `PathStyle.win32.normalize(a)`, `PathStyle.platform.join([a, b])` |
| `new Color(new RGBA(r, g, b, a))`, `new Color(new HSLA(...))`, `new Color(new HSVA(...))` | `EditorColor(Rgba(r, g, b, a))`, `EditorColor.hsla(Hsla(...))`, `EditorColor.hsva(Hsva(...))` |
| `HSLA.fromRGBA(rgba)`, `HSLA.toRGBA(hsla)` and those of `HSVA` | `Hsla.fromRgba(rgba)`, `hsla.toRgba()` |
| `color.transparent(factor)` | `color.fade(factor)`, because `EditorColor.transparent` is a constant |
| `color.getRelativeLuminance()` | `color.relativeLuminance` |
| `color.flatten(a, b)` | `color.flatten([a, b])` |
| `Color.getLighterColor(of, relative, factor)`, `getDarkerColor` | `of.toLighterThan(relative, factor)`, `toDarkerThan` |
| `Color.Format.CSS.formatHex(color)`, `formatHexA(color, true)`, `formatRGB(color)`, `formatHSL(color)` | `color.formatHex()`, `formatHexA(compact: true)`, `formatRgb()`, `formatHsl()` |
| `Color.Format.CSS.format(color)` | `color.toString()` |
| `Color.Format.CSS.parse(text)`, `parseHex(text)` | `EditorColor.parse(text)`, `EditorColor.parseHex(text)` |
| `ProviderId.fromExtensionId(id)` | `ProviderId(extensionId: id)` |
| `BracketTokens.createFromLanguage(config, provider)` | `BracketTokens.fromLanguage(config, provider)` |
| `tokens.getRegExpStr()`, `regExpGlobal` | `tokens.regExpPattern`, `regExp` |
| `new Token(length, TokenKind.Text, -1, ids, node)` | `TextToken(length)`; `OpeningBracketToken(node, bracketId: ...)` and `ClosingBracketToken(...)` for the others |
| `parseDocument(tokenizer, edits, oldNode, createImmutableLists)` | `parseDocument(tokenizer, edits, oldNode: ..., createImmutableLists: ...)` |
| `new BracketPairsTree(model, getLanguageConfiguration)`, `tree.onDidChange` | `BracketPairsTree(model, getLanguageConfiguration, onDidChange: ...)` |
| `new BracketPairGuidesClassNames().getInlineClassNameOfLevel(level)`, `activeClassName` | `IndentGuide.className`, made of `level`, `isActive` and `isOfBrackets` |
| `service.register(languageId, configuration, priority)` | `service.register(languageId, configuration, priority: ...)` |
| `config.getAutoClosingPairs()`, `getSurroundingPairs()`, `getWordDefinition()` | `config.autoClosingPairs`, `surroundingPairs`, `wordDefinition` |
| `PLAINTEXT_LANGUAGE_ID`, `PLAINTEXT_EXTENSION`, `NullState` | `kPlaintextLanguageId`, `kPlaintextExtension`, `kNullState` |
| `ModesRegistry`, `TokenizationRegistry` as objects | `modesRegistry`, `tokenizationRegistry` |
| `support.tokenize(line, hasEOL, state)`, `tokenizeEncoded(line, hasEOL, state)` | `support.tokenize(line, state, hasEol: ...)`, `tokenizeEncoded(line, state, hasEol: ...)` |
| `registry.getColorMap()`, `getDefaultBackground()` | `registry.colorMap`, `defaultBackground` |
| `observableValue('name', 0)`, `observableValueOpts({ equalsFn }, 0)` | `ObservableValue(0, equals: ...)` |
| `observableValue<number, string>('name', 0)` | `ObservableValueWithChange<int, String>(0)` |
| `value.set(1, undefined)` | `value.set(1, null)` |
| `observableSignal<T>('name')`, `constObservable(1)` | `ObservableSignal<T>()`, `ConstObservable(1)` |
| `derived(this, reader => ...)`, `derivedOpts({ equalsFn }, ...)` | `derived((reader) => ..., equals: ...)` |
| `autorunWithStore((reader, store) => ...)` | `autorun((reader) {...})` with `reader.store` |
| `recordChanges({ a, b })`, `changes.a`, `change.key` | `recordChanges([a, b])`, `changes.valueOf(a)`, `change.observable` |
| `Event.fromObservable(obs, store)`, `Event.fromObservableLight(obs)` | `Event.fromObservable(obs, store)`, `Event.fromObservableLight(obs)` |
| `TextModelSearch.findMatches(model, params, range, captureMatches, limit)` and the others | `TextModelSearch(model).findMatches(params, range, captureMatches: ..., limitResultCount: ...)` |
| `new SearchParams(text, isRegex, matchCase, wordSeparators)` | `SearchParams(text, isRegex: ..., matchCase: ..., wordSeparators: ...)` |
| `isEditStackElement(element)` | `element is EditStackElement` |
| `element.setModel(uri)`, `getMissingModels()`, `setDelegate(delegate)` | `element.releaseModel(uri)`, `missingModels`, `delegate = delegate` |
| `createTextBuffer(text, defaultEOL)` | `createTextBufferFactory(text).create(defaultEol)` |
| `TextModel.DEFAULT_CREATION_OPTIONS`, `TextModel.resolveOptions(buffer, options)` | `kDefaultTextModelCreationOptions`, `resolveTextModelOptions(buffer, options)` |
| `new TextModel(source, languageId, options, uri, ...)` | `TextModel(source: ..., languageId: ..., creationOptions: ..., uri: ..., ...)` |
| `model.setLanguage(selection)` | `model.setLanguageSelection(selection)` |
| `model._setValueFromTextBuffer`, `model._overwriteVersionId(1)`, `model._hasListeners()` | private, `model.overwriteVersionId(1)`, `model.hasListeners` |
| `new TokenizerWithStateStoreAndTextModel(lineCount, support, model, codec)` | `TokenizerWithStateStore(model, support, initialState, codec)` |
| `tokenization.todo_resetTokenization()`, `hasCompleteSemanticTokens()`, `hasSomeSemanticTokens()` | `tokenization.resetTokenization()`, `hasCompleteSemanticTokens`, `hasSomeSemanticTokens` |
| `view.setVisibleLines(lines, stabilized)` | `view.setVisibleLines(lines, stabilized: ...)` |
| `store.getFirstInvalidEndStateLineNumber()`, `getFirstInvalidEndStateLineNumberOrMax()`, `allStatesValid()` | `store.firstInvalidEndStateLineNumber`, `firstInvalidEndStateLineNumberOrMax`, `allStatesValid` |
| `store.acceptChange(new LineRange(start, end), newLength)` | `store.acceptChange(start, end - start, newLength)` |
| `queue.addRangeAndResize(range, newLength)` | `queue.addRangeAndResize(start, endExclusive, newLength)` |
| `scheduler.isScheduled()` | `scheduler.isScheduled` |
| `runWhenGlobalIdle(deadline => deadline.timeRemaining())` | `runWhenGlobalIdle((timeRemaining) => timeRemaining)` |
| `ColorScheme.HIGH_CONTRAST_DARK`, `isDark(type)`, `isHighContrast(type)` | `EditorColorScheme.highContrastDark`, `type.isDark`, `type.isHighContrast` |
| `editorBackground`, `registerColor(id, defaults, description)` | `kEditorBackground`, `ColorContribution(id, dark: ..., light: ..., hcDark: ..., hcLight: ...)` in the list of its file |
| `registerColor(id, value, description)` with one value | `ColorContribution.all(id, value)` |
| `theme.getColor('editor.background')`, `themeColorFromId(editorBackground)` | `theme.getColor(kEditorBackground)`, `kEditorBackground` itself |
| `transparent(value, 0.5)`, `darken(value, 0.2)` and the others, `'#ffffff'`, `'foreground'` | `ColorValue.transparent(value, 0.5)`, `.darken(value, 0.2)`, `.hex('#ffffff')`, `ColorIdentifier('foreground')` |
| `resolveColorValue(value, theme)`, `executeTransform(value, theme)` | `value.resolve(theme)` |
| `getColorRegistry().getColors()` | `colorRegistry.colors` |
| `registerThemingParticipant((theme, collector) => collector.addRule('.a { color: ... }'))` | `registry.register((theme, addStyle) => addStyle('a', ClassStyle(color: ...)))` of a `ThemingRegistry` |
| `EditorOption.readOnly` with its number, `EditorOptions.readOnly` with its default | `EditorOption.readOnly`, `EditorOption.readOnly.defaultValue` |
| `IEditorOptions` | `EditorOptions(readOnly: true)`, or `EditorOptions.fromJson(settings)` |
| `'languageDefined'` of `EditorAutoClosingStrategy` and the other texts of options | `.languageDefined`: enum values of the same name |
| `EditorOptions.multiCursorPaste` `'spread' \| 'full'` | `MultiCursorPaste` |
| `lineNumbers: 'on'` or a function, `{ renderType, renderFn }` | `EditorLineNumbers.on`, `.custom(render)` |
| `lineDecorationsWidth: 10` or `'1.5ch'` | `LineDecorationsWidth.pixels(10)`, `.characters(1.5)` |
| `EditorLayoutInfoComputer.computeLayout(options, env)` | `EditorLayoutInfo.compute(env, options)` |
| `new ConfigurationChangedEvent(values)` after comparing in `editorConfiguration.ts` | `options.changesFrom(previous)`, null if nothing changed |
| `InputMode.getInputMode()`, `setInputMode('overtype')`, `onDidChangeInputMode` | `globalInputMode.mode`, `globalInputMode.mode = .overtype`, `globalInputMode.onDidChange`; `InputMode` is the enum |
| `new CursorConfiguration(languageId, modelOptions, configuration, service)` | `CursorConfiguration(languageId, modelOptions, options, service)` |
| `CursorState.fromModelState(s)`, `fromViewState(s)` | `PartialModelCursorState(s)`, `PartialViewCursorState(s)` |
| `CursorState.fromModelSelection(s)`, `fromModelSelections(list)` | `PartialModelCursorState.fromSelection(s)`, `fromSelections(list)` |
| `state.hasSelection()`, `state.move(inSelectionMode, line, column, leftover)` | `state.hasSelection`, `state.move(line, column, leftover, inSelectionMode: ...)` |
| `MoveOperations.moveLeft(config, model, cursor, inSelectionMode, n)` and the others | `MoveOperations(config, model).moveLeft(cursor, n, inSelectionMode: ...)` |
| `MoveOperations.leftPosition(model, position)`, `rightPosition(model, line, column)` | `leftPosition(model, position)`, `rightPosition(model, position)` |
| `ColumnSelection.columnSelectUp(config, model, data, isPaged)` and the others | `ColumnSelection(config, model).columnSelectUp(data, isPaged: ...)` |
| `AtomicTabMoveOperations.atomicPosition`, `whitespaceVisibleColumn`, `Direction` | `atomicTabPosition`, `whitespaceVisibleColumn`, both null instead of -1, `AtomicTabMoveDirection` |
| `cursors.getPrimaryCursor()`, `getTopMostViewPosition()`, `getLastAddedCursorIndex()` | `cursors.primaryCursor`, `topMostViewPosition`, `lastAddedCursorIndex` |
| `WordOperations.moveWordLeft(wordSeparators, model, position, type, hasMulticursor)` and the others, `WordPartOperations` | `WordOperations(wordSeparators, model).moveWordLeft(position, type, hasMulticursor: ...)` |
| `getInheritIndentForLine(autoIndent, model, line, honorIntentionalIndent, service)` and the others of `autoIndent.ts` | `AutoIndent(autoIndent, service).getInheritIndentForLine(model, line, honorIntentionalIndent: ...)` |
| `ShiftCommand.shiftIndent(line, column, tabSize, indentSize, insertSpaces)`, `IIndentConverter` | `IndentConverter(...).shiftIndentBefore(line, column)`, `.shiftIndent(indentation)` |
| `new IndentationContextProcessor(model, service).getProcessedTokenContextAroundRange(range)` | `IndentationContext(model, range, service)` |
| `DeleteOperations.deleteLeft(prevEditOperationType, config, model, selections, autoClosedCharacters)` | `DeleteOperations(config, model).deleteLeft(prevEditOperationType, selections, autoClosedCharacters)` |
| `TypeOperations.typeWithInterceptors(isDoingComposition, prevEditOperationType, config, model, selections, autoClosedCharacters, ch)` | `TypeOperations(config, model).type(prevEditOperationType, selections, autoClosedCharacters, character, isDoingComposition: ...)` |
| `TypeOperations.compositionEndWithInterceptors(...)`, `paste(...)` and the others | `TypeOperations(config, model).compositionEnd(...)`, `paste(...)` |
| `EnterOperation.lineInsertBefore`, `lineInsertAfter`, `lineBreakInsert` | `EnterOperation(config, model).insertLineBefore`, `insertLineAfter`, `insertLineBreak` |
| `BaseTypeWithAutoClosingCommand.closeCharacterRange`, `enclosingRange` | `TypeWithAutoClosingCommand.pair?.closeCharacter`, `enclosing` |
| `SimpleCharacterTypeOperation`, `CompositionOperation`, `shouldSurroundChar` | `typeText`, `typeComposition`, `SurroundSelectionOperation.getClosingCharacter` |
| `CommandExecutor.executeCommands(...)` of `cursor.ts` | `executeCommands(...)` of `command_executor.dart` |
| `new CursorWordLeft()`, `new DeleteWordLeft()` and the others | `WordCommands.cursorWordLeft`, `WordCommands.deleteWordLeft`, by their ids |
| `command.runEditorCommand(accessor, editor, args)` | `command.execute(editor, arguments)`, `command.executeJson(editor, json)`, which also ask `isEnabled` |
| `CoreNavigationCommands.CursorLeft.runCoreEditorCommand(viewModel, { source })` | `CoreNavigationCommands.cursorLeft.execute(editor, null, source)` |
| `CoreNavigationCommands.MoveTo.runCoreEditorCommand(viewModel, { position, viewPosition, revealType })` | `CoreNavigationCommands.moveTo.execute(editor, MoveToArguments(position: ..., viewPosition: ..., reveals: ...))` |
| `CoreNavigationCommands.CursorMove.runCoreEditorCommand(viewModel, { to: 'left', by: 'halfLine' })` | `CoreNavigationCommands.cursorMove.execute(editor, CursorMoveArguments(to: .left, by: .halfLine))` |
| `CursorMoveCommands.moveTo(viewModel, cursor, inSelectionMode, position, viewPosition)` and the others | `CursorMoveCommands(viewModel).moveTo(cursor, position, inSelectionMode: ..., viewPosition: ...)` |
| `CursorMoveCommands.expandLineSelection(viewModel, cursors)` and others that take a list | `expandLineSelection(cursor)` for each cursor |
| `CursorMoveCommands.simpleMove`, `viewportMove` with a direction | `CursorMoveCommands(viewModel).move(cursors, arguments)` |
| `viewModel.getCursorStates()`, `getPrimaryCursorState()`, `getCompletelyVisibleViewRange()`, `getHiddenAreas()` | `viewModel.cursorStates`, `primaryCursorState`, `completelyVisibleViewRange`, `hiddenAreas` |
| `viewModel.revealAllCursors(source, true, true)` | `viewModel.revealAllCursors(source, horizontally: true, minimally: true)` |
| `status(message)` of `aria.ts` in a command | `editor.announce(message)` |
| `EditorContextKeys.writable` and other preconditions | `command.isEnabled(editor)` |
| `KeyMod.CtrlCmd \| KeyCode.LeftArrow` | `KeyPress(.leftArrow, ctrlCmd: true)` |
| `KeyChord(KeyMod.CtrlCmd \| KeyCode.KeyK, KeyMod.CtrlCmd \| KeyCode.KeyX)` | `KeyPress(.keyK, ctrlCmd: true, then: .new(.keyX, ctrlCmd: true))` |
| `ICursorPositionChangedEvent`, `ICursorSelectionChangedEvent` | `CursorPositionChangedEvent`, `CursorSelectionChangedEvent` |
| `cursors.getSelections()`, `getCursorStates()`, `getPrimaryCursorState()`, `getAutoClosedCharacters()` | `cursors.selections`, `cursorStates`, `primaryCursorState`, `autoClosedCharacters` |
| `cursors.setHasFocus(true)`, `setPrevEditOperationType(type)`, `setCursorColumnSelectData(data)` | `cursors.hasFocus = true`, `prevEditOperationType = type`, `cursorColumnSelectData = data` |
| `cursors.saveState()`, `restoreState(events, states)` | `cursors.selections`, `restoreSelections(events, selections)` |
| `cursors.type(events, text, source?)` and the others whose source can be missing | the source is always given: `kKeyboardSource`, `kProgramSource` or a text |
| `CoreEditingCommands.DeleteLeft.runCoreEditingCommand(editor, viewModel, args)` | `CoreEditingCommands.deleteLeft.execute(editor, null)` |
| `new ViewRevealRangeRequestEvent(source, minimal, range, selections, ...)` | `ViewRevealRangeRequestEvent`, or `ViewRevealSelectionsRequestEvent` for selections |
| `onLinesChanged(e)` and the other 17 methods of `ViewEventHandler` | `handleEvent(event)` with a switch |
| `handler.shouldRender()`, `setShouldRender()` | `handler.shouldRender`, `forceShouldRender()` |
| `new ViewDecorationsChangedEvent(null)`, `new ViewDecorationsChangedEvent(e)` | `ViewDecorationsChangedEvent.all()`, `ViewDecorationsChangedEvent.ofModel(event)` |
| `new ViewLinesDeletedEvent(from, to)` and the others about lines | `ViewLinesDeletedEvent(fromLineNumber: from, toLineNumber: to)` |
| `new Viewport(top, left, width, height)` | `(top: ..., left: ..., width: ..., height: ...)`, a record |
| `viewLayout.setMaxLineWidth(width)`, `setOverlayWidgetsMinWidth(width)` | `viewLayout.maxLineWidth = width`, `overlayWidgetsMinWidth = width` |
| `viewLayout.changeSpecialLineHeights(callback)` | `viewLayout.changeLineHeights(callback)` |
| `viewLayout.setScrollPosition({ scrollTop }, ScrollType.Smooth)` | `viewLayout.setScrollPosition(.smooth, scrollTop: scrollTop)` |
| `configuration.setModelLineCount(count)`, `setViewLineCount(count)` | `configuration.modelLineCount = count`, `viewLineCount = count` |
| `theme.update(value)` of `EditorTheme` | `theme.value = value` |
| `helper.getInverseEditOperations()`, `command.insertsAutoWhitespace?` | `helper.inverseEditOperations`, `command.insertsAutoWhitespace`, never null |
| `new LinePart(end, type, metadata, containsRTL)`, `LinePartMetadata.PSEUDO_AFTER` | `LinePart(end, type, metadata, containsRtl: ...)`, `LinePartMetadata.pseudoAfter` |
| `isModelDecorationVisible(model, decoration)`, `isModelDecorationInComment`, `isModelDecorationInString` | `decoration.isVisibleIn(model)`, `isInComment`, `isInString` |
| `LineDecorationsNormalizer.normalize(text, decorations)`, `LineDecoration.compare(a, b)` | `normalizeLineDecorations(text, decorations)`, `a.compareTo(b)` |
| `new InjectedTextInlineDecorationsComputer(context).getInlineDecorations(line)` | `data.getInlineDecorations(baseViewLineNumber)` on `ModelLineProjectionData` |
| `data.injectionOffsets`, `data.injectionOptions` | `data.injections`, a list of `LineInjection` |
| `createModelLineProjection(data, isVisible)`, `line.setVisible(isVisible)` | `ModelLineProjection.create(data, isVisible: isVisible)`, `line.copyWith(isVisible: isVisible)` |
| `manager.setPixelRatio(ratio)`, `manager.getId2Color()[id]` | `manager.pixelRatio = ratio`, `manager.getColor(id)` |
| `renderViewLine(input, sb)`, `renderViewLine2(input).html` | `input.render()..writeHtml(sink)`, `input.render().toHtml()` |
| `output.containsForeignElements` | `line.hasForeignElementsBefore`, `line.hasForeignElementsAfter` |
| `mapping.getDomPosition(column)`, a `DomPosition` | `mapping.getPartPosition(column)`, a `PartPosition` |
| `lineRangeMapping.toRangeMapping2(original, modified)` | `mapping.toValidRangeMapping(originalLines, modifiedLines)` |
| `getLineRangeMapping(mapping, original, modified)` | `mapping.toLineRangeMapping(original, modified)` |
| `lineRangeMappingFromRangeMappings(alignments, original, modified, true)` | `lineRangeMappingsFromRangeMappings(alignments, original, modified, dontAssertStartLine: true)` |
| `IChange`, `lineRangeMappingFromChange(change)`, `lineRangeMappingToChange(mapping)` | `ChangedLines`, `LineRangeMapping.fromChange(change)`, `mapping.toChange()` |
| `LineRangeMapping.inverse(mappings, 5, 6)` | `LineRangeMapping.inverse(mappings, originalLineCount: 5, modifiedLineCount: 6)` |
| `ILinesDiffComputerOptions`, `maxComputationTimeMs: 0` | `LinesDiffComputerOptions`, `maxComputationTime: null` |
| `new MyersDiffAlgorithm().compute(a, b, timeout)`, `new DynamicProgrammingDiffing().compute(a, b, timeout, score)` | `computeMyersDiff(a, b, timeout: timeout)`, `computeDynamicProgrammingDiff(a, b, timeout: timeout, equalityScore: score)` |
| `DiffAlgorithmResult.trivialTimedOut(a, b)` | `DiffAlgorithmResult.trivial(a, b, hitTimeout: true)` |
| `diff.getStarts()`, `diff.getEndExclusives()` of `SequenceDiff` | `diff.starts`, `diff.endExclusives` |
| `getExternalLinesDiffComputer(true)`, `advanced-wasm` | `PackageLinesDiffComputer()` |
| `computer.computeDiffWithRawChanges(a, b, options)` | `computer.computeDiffWithRawChanges(a, b, options)`, a record with `diff` and `rawChanges` |
