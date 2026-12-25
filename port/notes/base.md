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
- **`arrays.ts` has only `binarySearch2` and `CallbackIterable`.** What else the ported files import from it is in the SDK or in `package:collection`, which `donaco` may use: `Comparator`, `compareBy` and `numberComparator` are a comparison function. `forEachAdjacent`, `forEachWithNeighbors` and `pushMany` are loops, `equals` is `ListEquality`. Port `ArrayQueue` and the others when a unit needs them.
  - `binarySearch(list, key, compare)` is `binarySearch2(list.length, (i) => compare(list[i], key))`. The `binarySearch` of `package:collection` gives -1 for every key that is missing, without the place to insert it. Upstream reads that place with `~index`; write `-(index + 1)`. `~` gives the same for the negative results, but on the web not for an index that was found.
  - `CallbackIterable` has the names of `Iterable` where it has the member: `toList`, `where`, `lastWhereOrNull` for `toArray`, `filter`, `findLast`, and `CallbackIterable.empty()`. It is no `Iterable`, because its items cannot be asked for one by one. `findLastMaxBy` keeps its name although it takes the first of equal items, unlike `findLastMax` of `arrays_find.dart`. Not ported: `forEach`, `some` and `findFirst`, which the editor does not use.
- **`equals` of `objects.ts` has no port:** it compares unnamed objects. In Dart these are records or classes with `==`, as for `bracketPairColorizationOptions` in `model.ts` and `modelService.ts`. For lists and maps take `ListEquality` and `MapEquality` of `package:collection`: `allowedCharacters` and `allowedLocales` in `editorOptions.ts` are maps.
- **`buffer.ts` and `stream.ts` have no port.** For reading and writing numbers take `ByteData`, for `VSBuffer` `Uint8List`, and for a stream with its events data, error and end a `Stream`. `createTextBufferFactoryFromStream` takes a `Stream<String>`, and whoever makes it keeps this contract: the first chunk starts with U+FEFF if the file had a byte order mark, because `PieceTreeTextBufferBuilder` looks for it there and the file would lose it when it is saved; and an invalid byte is U+FFFD. `utf8.decoder` does neither: it drops the mark and throws a `FormatException`, and `Utf8Decoder(allowMalformed: true)` still drops the mark. A character that is cut in two by the end of a chunk has to stay whole. Upstream decodes each chunk alone and makes it U+FFFD.
- **`uuid.ts`:** `generateUuid` uses `Random.secure()` on the VM and the web. `isUUID` is not ported: neither the editor nor `base/common` uses it, only services of `platform` that are not in scope.
- **`MarkdownString` cannot change and stands for `IMarkdownString` too.** `isTrusted` is `trust`, a `MarkdownTrust`: `.none` for false and undefined, `.all` for true, and `.only([...])` for `{ enabledCommands: [...] }`, which counts as trusted also with an empty list. So a text that is not trusted cannot name commands, as upstream. A view asks `trust.isTrusted` whether it keeps a link to a command, and the opener asks `trust.allows` whether the command may run. The functions that build a text, such as `appendText`, come with the first unit that shows one. `markdownStringEqual`, which only `button.ts` of `base/browser` uses, tells a flag that is undefined from one that is false.
- **`ThemeColor` and `ThemeIcon` compare with `==`,** which stands for `ThemeIcon.isEqual`. `themeColorFromId(id)` is `ThemeColor(id)`, and `isThemeColor(x)` is `x is ThemeColor`. `ThemeColor` is a class and no extension type, so that this also works for upstream's `string | ThemeColor`.
- **`SetMap` of `map.ts` is a `Map` of sets:** `(map[key] ??= {}).add(value)` and `map[key]?.forEach(f)`. In the editor only `computeMovedLines.ts` uses it. An object without `==` keeps its identity as an element.
- **`arraysFind.ts` leaves out what the SDK has:** `findFirst`, `findFirstIdx`, `findLast` and `findLastIdx` are `indexWhere`, `lastIndexWhere` and the like, and `mapFindFirst(items, f)` is `items.map(f).nonNulls.firstOrNull`, which also stops at the first result. `findFirstIdxMonotonous` is not ported because no file of the editor or of `base/common` uses it.
- **`js_number.dart` is ours.** `formatJsNumber` writes a `double` as JavaScript does, because `1.0.toString()` is `1.0` on the VM and `1` on the web. `kMaxSafeInteger` is `Number.MAX_SAFE_INTEGER`.
- **`strings.ts` has only what the editor and `base/common` use**, found with the TypeScript type checker.
  - In the SDK: `compare` is `compareTo`, `compareSubstring` is `compareTo` on two substrings, `escapeRegExpCharacters` is `RegExp.escape`, which escapes the same characters.
  - Not yet: `convertSimple2RegExpPattern`, which only `filters.ts` uses. Add it with that file.
  - Used by neither: `Ellipsis`, `charCount`, `count`, `escapeControlAndFormatCharacters`, `forAnsiStringParts`, `format2`, `fuzzyContains`, `getIndentationLength`, `getNLines`, `indexOfPattern`, `joinStrings`, `lcut`, `rcut`, `multibyteAwareBtoa`, `removeAnsiEscapeCodes`, `removeAnsiEscapeCodesFromPrompt`, `replaceAsync`, `splitLinesIncludeSeparators`, `stripUTF8BOM`, `truncate`, `truncateMiddle`, `truncateLongLines` and `uppercaseFirstLetter`.
- **Lower case is that of the SDK.** On the VM `toLowerCase` maps one character to one and has older tables than JavaScript: `\u0130` becomes `i` without the dot above, a sigma at the end of a word becomes `σ`, and 465 letters stay as they are (Dart 3.14.3 compared with Node 26.5), among them Cherokee, Georgian, Old Hungarian, Osage and 50 Latin ones; 267 are beyond U+FFFF. `compareIgnoreCase`, `equalsIgnoreCase`, `containsUppercaseCharacter` and the like differ from upstream for these letters on the VM, and agree on the web. The editor uses them for the labels of suggestions, for file extensions and names of languages, and `toLowerCase` for brackets, see [languages.md](languages.md). The scenario `strings` leaves such letters out.
- **`kNoCodePoint` (-1) stands for `NaN`,** which upstream's `charCodeAt` gives outside of a string. Upstream's search for the grapheme break type of `NaN` ends at the root of its tree, which is a Hangul syllable (LVT). `getGraphemeBreakType` keeps that, because `prevCharLength` and `getCharContainingOffset` meet it at the ends of a line.
- **`createRegExp` has no option `global`.** A Dart `RegExp` has no `lastIndex`; `allMatches(text, start).firstOrNull` takes its place. It throws when `start` is after the end of the text, where `exec` gives null. The port of `textModelSearch.ts` must do so.
- **Do not loop over `allMatches` of a pattern with `unicode: true` that may match an empty text.** On the web the iterator of Dart 3.14.3 looks for a surrogate pair at the wrong index (`_AllMatchesIterator.moveNext` in the SDK's `regexp_helper.dart`). `\b` in `zAAB😀` never ends, and in `😀B` it misses the last match. The VM is right. Use `matchesFrom` of `reg_exp.dart`, which is ours: it takes one match at a time and steps over an empty one as JavaScript's `matchAll` does, by 2 before a surrogate pair. It does not stand for upstream's `Searcher`, which steps by 2 without the flag `u` too, and stops at a match that reaches the end of the text.
- **Three questions about a text are loops and not regular expressions,** because the text buffer asks them with each key: `isBasicAscii`, `containsUnusualLineTerminators` and `containsRtl`, which uses its expression only for a text with a code unit that can begin a match. The ranges in the loop come from the expression; both have to change together. The scenario `typing` compares the answers.
- **`format` writes a value as Dart does:** null is `null` and not `undefined`, and `1.0` is `1.0` on the VM. Pass integers or strings.
- **`containsInvisibleCharacter` counts a space, `isInvisibleCharacter` does not.** So does upstream.
- **`strings_data.dart` was written by a script from upstream's JSON.** The scenario `unicode` compares the tables of every locale and the properties of every code point with upstream.
- **`assert.ts` has `assertThat` for `assert`,** which is a statement in Dart that runs only in development. The error object is a parameter of its own. Not ported: `ok`, which upstream has deprecated and neither the editor nor `base/common` uses (`platform/registry/common/platform.ts` does: its port takes `assertThat`), and `assertNever` and `softAssertNever`, because a `switch` over an enum or a sealed class must cover all cases.
- **More of `base/common` is in the SDK or `package:collection`:** `groupAdjacentBy(items, f)` is `items.splitBetween((a, b) => !f(a, b))`, and `Lazy` is a `late final` field, unless upstream reads its `rawValue`, which does not create the value (`codeActionController.ts`, `parameterHints.ts`, `inMemoryTextModelService.ts`): then use a nullable field. A `late final` field also runs its initializer again after an error, which `Lazy` keeps. The integers of `buffer.ts` are `setUint32`, `getUint16` and so on of `ByteData`; its default is big endian, so that the functions with `LE` need `Endian.little`. For a small cache a `Map` keeps the order of insertion: remove and insert an entry to make it the newest. Port `LinkedList`, `LRUCache` and `VSBuffer` with the first unit that needs more than this.

## Lifecycle

- **`dispose(x)` of upstream has two forms in Dart.** For one object it is `x?.dispose()`, for a collection `list.disposeAll()`. A function `dispose` could not be called inside a class that has a method `dispose`. `disposeAll` returns nothing: `this._x = dispose(this._x)` for an array is `_x.disposeAll(); _x = [];`.
- **`_register` is `registerDisposable`, `_store` is `store`.** Both are `@protected`. The name `register` is taken: `LanguageConfigurationService` extends `Disposable` and has a public `register` with other parameters.
- **Register in the body of the constructor, not with `late final`.** `private readonly _onDidChange = this._register(new Emitter())` cannot be a field in Dart, because an initializer has no `this`. `late final` compiles, but runs at the first use: the order in which things are disposed of changes, and a first use after `dispose` leaks. Write `final _onDidChange = Emitter<void>();` and in the body `this { registerDisposable(_onDidChange); }`, in upstream's order.
- **An object literal with `dispose` becomes `toDisposable`**, which calls its function once. Where upstream relies on a second call, write a class. The tracker follows the result of `toDisposable`, but not an object literal of upstream: where a test of leaks then fails, write a class too.
- **`live_map.dart` is ours.** The maps and sets of Dart throw when they change while something iterates over them, those of JavaScript go on. `DisposableStore` and `DisposableMap` need that, because a disposable may add others or remove some while the store is cleared. `DisposableStore` has a `LiveSet`, which takes less time than a map. A `LiveMap` has the order of a JavaScript `Map` in every case; the scenario `liveMap` compares the two. `disposeAll` takes what is in the collection at the start. To delete an element of a large store costs about twice as much as with a map of identities, unless the elements go in the order in which they came; to add one costs less than half, so that both together are faster in every order.
- **`DisposableMap()` compares keys with `==`.** Where upstream's keys are objects, use `DisposableMap.identity()`. The parameter `store` of upstream is only for `DisposableResourceMap`.
- **An error keeps its stack trace.** `AggregateError` is ours, for the one of JavaScript; each of its `errors` is an `AsyncError`, which is a pair of an error and a stack trace.
- **`ReferenceCollection<T, A>`:** the further arguments of `acquire` are one value of the type `A`, for example a record, or `Never`.
- **`console.dart` is ours.** `consoleWarn` prints, so that an application can take the text with a zone.
- **The tracker is ported because upstream's tests look for leaks with it.** `ensureNoDisposablesAreLeakedInTestSuite` is in `test/base/test/common/utils.dart`. Call it in every group where upstream does. It reports the leaks of a test that failed too, because a tear down cannot tell; upstream does not. It costs nothing when no tracker is set.
- **Not ported,** because neither the editor nor `base/common` uses them: `DisposableSet`, `DisposableResourceMap`, `MandatoryMutableDisposable`, `AsyncReferenceCollection`, `ImmortalReference`, `disposeIfDisposable`, `thenIfNotDisposed`, `thenRegisterOrDispose`, `GCBasedDisposableTracker`, `DISABLE_DISPOSED_WARNING` and the parameter `preComputedLeaks`. `isDisposable(x)` is `x is IDisposable`; upstream also accepts a type with an optional `dispose`, such as `CompletionList`, which then must declare it. `acquire` and `release` of `RefCountedDisposable` return nothing, because no caller uses the result.

## Events

- **An `Event` is a class around a function.** `event(listener)` is `event.listen(listener)`, and `Event.once(event)`, `filter`, `debounce`, `chain` and `runAndSubscribe` are methods. An event of our own is `Event((listener) => ...)`, which returns an `IDisposable`.
- **`listen` takes only the listener.** `event(this.f, this, store)` is `store.add(event.listen(_f))`: in Dart a method keeps its object.
- **An event without a value is an `Event<void>`,** fired with `fire(null)`. Its listeners have a parameter: `listen((_) => ...)`.
- **The options of an `Emitter` are named parameters.** The callbacks such as `onWillAddFirstListener` get no emitter. `onListenerError` also gets the stack trace.
- **A leak of a listener is reported as `_Listener<T>`,** where upstream says `FunctionDisposable`: the object that the emitter keeps is also the one that removes it, which saves an object and a closure for each listener.
- **Emitters of different types that share a queue:** when `onListenerError` throws, a listener can be due for the value of another emitter. Upstream calls it with that value. Dart cannot, and `onListenerError` gets a `TypeError`.
- **An emitter in a field** is registered in the body of the constructor, see "Lifecycle".
- **A listener knows its place in the list of its emitter,** and is itself the `IDisposable` that `listen` returns. Upstream searches the list for each listener that is removed and makes a container, a function and a disposable for it.
- **The same function can be added twice** and is then called twice, as in upstream.
- **Listeners are called at once and in order.** A `fire` during a delivery first finishes that delivery. `EventDeliveryQueue()` does this for several emitters; upstream's name is `createEventDeliveryQueue()`.
- **`debounce`:** `delay` is a `Duration`, and null means the end of the microtask, for upstream's `MicrotaskDelay`. One difference: upstream sometimes calls the listeners with `undefined`, after a listener of a `leading` event fired the source again, after `merge` threw for an event behind a `leading` one, and with `flushOnListenerRemove` when the time is over after a removed listener made the events fire early. The port leaves that call out if the type of the event has no null, and passes null otherwise.
- **`chain`:** `latch` compares as `===` does: numbers and strings by value, other objects by identity. Pass `equals` for more.
- **`LinkedList`** is an `Iterable`, with `length` for `size`. `push` and `unshift` return the function that removes the element. When it is called after `shift`, `pop` or `clear` took the element, the list loses others: one more at that end, or all if the element was the only one or `clear` took it. Upstream does the same, and `keybindingCancellation.ts` runs into it. One difference: upstream's mark for "no element" is a node that all lists share and change, so that such a call can throw there or bring back elements, also of another list. In the port nothing more happens.
- **`CancellationToken`** is a class with the constants `none` and `cancelled`. `CancellationToken.throwIfCanceled(token)` is `token.throwIfCanceled()`, `isCancellationToken(x)` is `x is CancellationToken`, and `source.dispose(true)` is `source.dispose(cancel: true)`.

**Open:** `Event.toPromise` returns a `CancelablePromise` of `async.ts`, which uses it itself, as do tests of the editor.

**Not ported.** Counted on 2026-12-23 over the units of the ledger that are not `skip`, by their imports; `base/common` and `platform` may need more when their port starts.

- **`event.ts`:** `AsyncEmitter`, `DebounceEmitter`, `MicrotaskEmitter`, `EventMultiplexer`, `DynamicListEventMultiplexer`, `EventBufferer`, `Relay`, `ValueWithChangeEvent`, `trackSetChanges`, `EventProfiling`, and of `Event` `map`, `forEach`, `signal`, `reduce`, `accumulate`, `throttle`, `latch`, `split`, `buffer`, `defer`, `onceIf`, `forward` and the two for emitters of Node and the DOM. The trees and lists of `base/browser/ui` use some of them, such as `Relay`, `EventBufferer`, `Event.map` and `Event.signal`.
- **The warnings of upstream's development** about an emitter that is disposed of with listeners and about a `snapshot` without a store. Upstream has them switched off.
- **`ListenerLeakError.is`** is `error is ListenerLeakError`. Upstream also accepts an error that lost its class, for its telemetry.
- **`cancellation.ts`:** `CancellationTokenPool`, and the conversions from and to an `AbortSignal`, which Dart does not have.

## Observables

Decided on 2026-12-23: our own classes with the algorithm of upstream, not a `Stream` or a `ValueNotifier`, because neither knows a transaction or asks lazily whether something changed.

[naming.md](naming.md) has the table of the names.

- **No owner and no name are needed.** `debugName` is optional; `toString` and the message about an endless autorun use it.
- **`IObservable<T>` does not say how it changes.** Upstream has the type `IObservableWithChange<T, TChange>` for all, which with `unknown` says nothing. In Dart it is a subtype. A change without a description is null, so that null cannot describe one.
- **Two values are equal as with `===`:** `strictEquals` of `equals.dart` compares numbers, strings and booleans with `==`, and all else by identity. An equal new `OffsetRange` is thus a change, as upstream. `NaN` never equals itself. Functions are compared with `==`, because a method taken from an object is another object each time. **For a record give `equals`:** Dart leaves open whether two records are identical. `waitForState` therefore reads the observable itself and not through a derived with a record.
- **The observers are a `LiveSet` of `live_map.dart`,** which is ours. An observer may add and remove others while it is told of a change. An iteration then goes on as that of a JavaScript `Set`; the set of Dart throws. The scenario `liveSet` compares the two. See below for its speed.
- **A derived whose computation throws.** Upstream reports the error and gives `undefined`. In Dart that is no value of most types:
  - With observers the error is reported once, and `get()` throws it again, without a new computation, until a dependency changes. If null is a value of the type, `get()` gives null instead.
  - If there was a value before, that one stays, as upstream, and the observers are not told.
  - The first value after an error is a change. `equals` is not called, because there is nothing to compare with; for a type with null it gets null.
  - Who reads such a derived gets the error too and reports it once more. It depends on the derived all the same, and runs again when the error is over. Upstream adds the dependency only after the value was there.
  - Without observers `get()` throws, as upstream, and leaves no subscription behind. Upstream keeps them until there is a value. In the port that would also hold for a derived that only reads the one with the error, and would keep the old error.
  - `reportChanges()` of a derived does not throw while it is observed. `runOnChange` calls nothing before there is a first value, and `recomputeInitiallyAndOnChange` reports the error instead of a value. Upstream lets that error out of the transaction if the reaction was disposed of in it.
- **An unobserved derived whose computation brings an observer,** for example through an autorun that a change starts, keeps the subscriptions for it. Upstream ends them, and that observer misses all changes until something else runs it.
- **`observableFromEvent` whose function throws** at the first read: the reader is told with the first event that gives a value. Upstream never runs it again. In between it has no changes to report, so that `reportChanges()` throws only the first time.
- **A function given to `recomputeInitiallyAndOnChange` that throws** is called again with the next value. Upstream never calls it again.
- **A `beforeUpdate` or `createChangeSummary` of a change tracker that throws.** For a derived upstream then tries it again without end. The port reports the error once and counts as up to date, with the earlier value if there is one. It tries again when something changes that it had read before the error or for its last value, and then gets all changes since that value. What such a function itself sets or disposes of before it throws is not seen as a change; it should only read. This holds only when the function fails by itself: when another computation of the same derived ran meanwhile, and made the reader invalid, it goes on as upstream, which can be without end if `beforeUpdate` changes a dependency each time. An autorun ends in upstream too. It keeps only the dependencies it had read before the error, and the changes.
- **`derivedDisposable` can be read while it is computed,** by a reaction that this starts and that ends again. Upstream then fails with a `TypeError`.
- **`waitForState` always takes a predicate.** Without one upstream waits for a value: `(value) => value != null`. An error is what `isError` returns, apart from null and false; upstream also leaves out 0 and an empty string.
- **`runOnChange<T, C>` cannot infer `C`** from an observable that does not say how it changes. Write the types; a wrong `C` fails with the first change.
- **`handleBugIndicatingErrorRecovery` only reports the error,** and does not write it to the console too.
- **`runOnChange` also gets runs without a change:** an autorun can run again only because a dependency might have changed, when a computation sets a value.
- **The scenario `observables`** compares random graphs. All its types have null, and it leaves out what the points above say of functions that throw, apart from computations. The TypeScript side ends the subscriptions of a derived without observers as the port does, so it proves nothing about that. The tests in `observable_more_test.dart` cover the rest.

**Open,** each with the units in scope that use it. Counted in `src/vs/editor`, `src/vs/base` and `src/vs/platform` without their tests:

| Name | Users |
|---|---|
| `arrayEquals`, `equalsIfDefined`, `thisEquals` of `equals.ts`, mostly in the forms that end in `C`; also as `equals.arrayC` and so on | In `editor/common` only `abstractSyntaxTokenBackend.ts`, for the tokenization with tree-sitter, which comes later. Then `observableCodeEditor.ts`, `multiDiffEditorWidgetImpl.ts` |
| `structuralEquals` | `placeholderTextContribution.ts` |
| The option `lazy` of `observableValueOpts`, with `LazyObservableValue` | `observableCodeEditor.ts` |
| `derivedWithSetter` | `observableCodeEditor.ts`, `diffEditorSash.ts`, `gutterFeature.ts` |
| `subtransaction` | `accessibleDiffViewer.ts`, `diffEditorWidget.ts` |
| `disposableObservableValue` | `diffEditorWidget.ts`, `middleScrollController.ts` |
| `observableFromEvent.batchEventsGlobally` | `diffEditorWidget.ts` |
| `derivedConstOnceDefined` | `diffEditorOptions.ts` |
| `globalTransaction` | `compressedVirtualizedScrollView.ts`, `diffEditorItemTemplate.ts` |
| `ObservablePromise`, `ObservableResolvedPromise`, `observableFromValueWithChangeEvent`, `derivedObservableWithWritableCache` | `multiDiffEditorViewModel.ts`; the first one also in the tokenization with tree-sitter, which comes later |
| `mapObservableArrayCached` | `multiDiffEditorViewModel.ts`, `multiDiffEditorWidgetImpl.ts`, `virtualizedItemManager.ts` |
| `derivedObservableWithCache` | `placeholderTextContribution.ts` |
| `registerAutorunSelfDisposable` | `suggestModel.ts` |

**Not ported:**

- **Only for units that are out of scope,** one file of `contrib/inlineCompletions` each: `recordChangesLazy`, `asyncTransaction`, `autorunDelta`, `runOnChangeWithStore`, `runOnChangeWithCancellationToken`, `debouncedObservable`, `debouncedObservable2`, `observableFromPromise` and `observableReducerSettable`; `observableReducer` has only a test.
- **Without a user in `src/vs/editor`:** `ObservableMap`, `ObservableSet`, `ObservableLazy`, `ObservableLazyPromise`, `autorunPerKeyedItem`, `autorunSelfDisposable`, `autorunIterableDelta`, `derivedWithStore`, `derivedWithCancellationToken`, `isObservable`, `latestChangedValue`, `signalFromObservable`, `throttledObservable`, `wasEventTriggeredRecently` and `ValueWithChangeEventFromObservable`.
- **The logging and the debugger,** about a third of the lines, with `debugName.ts`, `debugLocation.ts` and `log` of an observable. They serve an extension of VS Code.
- **Tests elsewhere:** `debouncedObservable.test.ts` tests a function that only a unit out of scope uses, `throttledObservable.test.ts` one without a user, and `debug.test.ts` and `rpc.test.ts` test the debugger. Upstream skips the test `catches cyclic dependencies`, and so does the port. A derived that reads itself in a circle gets the last value, or `undefined` when there is none; in the port that is null, or an error if the type has no null.

**Speed.** `dart run parity/bin/benchmark.dart observables` measures the port and upstream with the same graphs. What made the difference:

- A map of identities in each derived and each source cost more than all else, so `LiveSet` searches at the expected place first, and a set of more than 8 elements has a small hash table of places instead of a map. With the map, observing 1000 deriveds and leaving them took 1.4 times as long as upstream, and 2.4 times on the web; now it takes as long.
- The question whether a dependency still counts, `_isDependency`, asks the set of the dependencies to be removed first. The other order misses the expected place each time and builds the index.
- A long chain of deriveds is computed by recursion, as upstream. `dart run parity/bin/benchmark.dart chain_length` finds where the stack ends once the code is warm: at 2460 deriveds compiled ahead of time, about 2600 to 3900 on the web, and about 5000 upstream in Node. In a fresh process a chain ends at about 1100 on the web and upstream; ahead of time it makes no difference. `Derived._recompute` therefore keeps little on the stack during the computation, and `derived` hands over its function without a closure around it; before, it ended at 1701 ahead of time.
- An update of a chain made four iterators and a list for each derived. `endUpdate` now copies the observers only if there are several, and nothing iterates over a set of dependencies to be removed that is empty. That took about 15% of the time. An object for each computation, `_Computation`, keeps the stack short; the version without it reached 2022 deriveds.

## Schedulers

`async.dart` and `platform.dart` have what the tokenization needs:

- **`RunOnceScheduler`** is a small class around a `Timer`. `schedule()` starts the time anew, `isScheduled` is already false while the function runs, and after `dispose()` a new `schedule()` calls nothing. The setter `delay`, `flush` and the parameter of `schedule` come with the first unit that uses them. `async.test.ts` has no test of the class, only of `ProcessTimeRunOnceScheduler`, which the editor does not use.
- **`setTimeout0` and `runWhenGlobalIdle` are variables**, like `operatingSystem`. donaco is pure Dart and knows neither frames nor the browser, so the view package, `fonaco` or `jonaco`, sets better ones. Upstream has `installFakeRunWhenIdle`, but only for a test. A test that replaces one sets it back.
- **On the web `fonaco` and `jonaco` have to set `setTimeout0`.** Without that it is a `Timer`, and browsers delay a nested one by 4 ms. [speed.md](speed.md) has the numbers. Upstream posts a message to the window instead. `scheduleMicrotask` is no substitute: it does not let the event loop go on.
- **`runWhenGlobalIdle` gives the callback a `Duration`,** the time that is left, and no `IdleDeadline`. The callers read it once, and nobody reads `didTimeout`. The parameter `timeout` has no user either. Without an idle callback the time is 15 ms, as upstream.
- **`StopWatch` is the `Stopwatch` of the SDK.**
- **Tests with timers** need no real time: the scenario `debounce` shows how the port and upstream run on a time of their own.

## Scrolling (`scrollable.ts`)

- **A position behind the end is the end and one before the start is the start, however far away it is.** Upstream cuts it to 32 bits with whole numbers, so that infinity and 3000000000 are the start and -3000000000 is the end.
- **A listener that begins new steps during a step waits for one picture.** Upstream then waits twice, and takes two steps for each picture until the end. The scenario `scrollable` takes the first away from upstream. As in upstream, the last step ends also those that its listener begins.

## URI, path and color

- **`URI` is `ResourceUri`,** because `Uri` belongs to `dart:core`. `Uri` cannot take its place: it changes what it parses, and the editor compares the exact components and texts.
- **`==` of a `ResourceUri` compares `toString()`,** as upstream's `isEqual` and `ResourceMap` do. `file:///C:/a` and `file:///c:/a` are equal although `path` differs. So a `Map<ResourceUri, ...>` finds what a `ResourceMap` finds, without a function for the key. One difference: when an equal key is set again, a `ResourceMap` and a `ResourceSet` give back the last one, a `Map` and a `Set` the first one. Code that shows the keys has to remove the entry first, which also moves it to the end. As in upstream, comparing one with half of a surrogate pair throws.
- **A `ResourceUri` is made in four ways:** `ResourceUri(scheme: ..., path: ...)` is `URI.from`, and `parse`, `file` and `fromJson` are `parse`, `file` and `revive`. `fromJson` checks nothing, as upstream.
- **`copyWith` is `with`.** An empty string removes a component, for which upstream also takes null.
- **`toJson` leaves out the caches `external`, `fsPath` and `_sep`,** which upstream writes when they are filled and reads again. `fsPath` is computed at each call, so that it follows `operatingSystem`.
- **The errors:** `parse`, `file`, the constructor and `copyWith` throw a `FormatException`, `joinPath` without a path a `StateError`, both with upstream's text. `toString` throws a `FormatException` for half of a surrogate pair, where upstream has a `URIError`. `Uri.encodeComponent` would write a replacement character.
- **The host in `toString` is written in the lower case of the SDK,** see `strings.ts` above for the letters beyond ASCII.
- **Not ported of `uri.ts`:** `isUri` is `x is ResourceUri`. `isUriComponents` is used by neither the editor nor `base/common`. The type `UriDto` describes values that were sent to another process, and `debug.description` is for the debugger of JavaScript.
- **`path.ts` has `PathStyle.posix`, `PathStyle.win32` and `PathStyle.platform`,** with the functions as methods; `join` takes a list. Only `normalize` and `join`, which `uri.ts` needs, and `basename`, which `editStack.ts` needs, are ported. `basename` keeps the separators at the end when the suffix is longer than the name, but not than the path, and ends with the name, as Node.js: `basename('a/bc//', 'xbc')` is `bc//`.
- **`operatingSystem` is set by the application,** because pure Dart does not know the system. It is a variable and no constant of the build, since a web application runs on every system. Nothing may keep a value that depends on it. A test that sets it sets it back to `.linux`. Agreed with the owner on 2026-12-23.
- **`Color` is `EditorColor`,** see the rule in [naming.md](naming.md).
- **`Rgba` has `a` from 0 to 1, `Rgba8` of `misc/rgba.dart` from 0 to 255.** `Rgba` limits and cuts what it gets, as upstream's constructor does.
- **`EditorColor.hsla(...)` and `.hsva(...)` keep what they got,** because `rgba` is less exact. Two colors are equal only if all three are, as upstream.
- **`Color.Format.CSS` is split up:** the formats are methods, `parse` and `parseHex` constructors or static methods of `EditorColor`. `parse` gives null for an unknown color and throws a `FormatException` for a wrong `rgb(...)`, where upstream throws an `Error`.
- **A black color that is made lighter than black is not a number** in `hsla.l`, as in upstream, and `formatHsl` writes `NaN%`. `num.clamp` takes such a value for the largest one and `round` throws, so that the port looks for it first.
- **Not ported of `color.ts`:** `ensureConstrast`, `getContrastRatio`, `reduceRelativeLuminace`, `increaseRelativeLuminace` and `isDarker`, which neither the editor, nor `base/common`, nor the themes use.

## Patterns for paths (`glob.ts`, `extpath.ts`)

- **`GlobPattern` stands for a pattern, `IRelativePattern`, `match` and `parse`.** `GlobPattern(pattern, base: base).matches(path)` is `match({ base, pattern }, path)`. The object keeps what it made of its pattern, where upstream has a cache for all patterns: whoever uses a pattern again keeps the object.
- **Not ported, because no file in scope uses it:** expressions with their siblings and basenames, the exclude exceptions, `patternsEquals` and `isEmptyPattern`. Of `extpath.ts` there is only `isEqualOrParent`, without `forcePosixSemantics`.
- **No pattern can hang.** Upstream makes a regular expression, which can try very many ways for a pattern with several `**`. The port follows all ways at once, so that the time grows only with the length of the path and of the pattern. What matches is the same, also where upstream surprises:
  - A pattern whose expression would be longer than 8192 characters never matches. `_Program` counts that length.
  - A pattern with a range in the wrong order, such as `[z-a]`, never matches.
  - A brace or a bracket that is not closed is left out, and nested braces end at the first `}`.
  - In a path of only letters, digits, `_`, `.` and `-`, also with `**/` before it, `/` stands for the separator of the system. In all other patterns it also stands for `\`.
- **The system is asked when a path is matched,** because the application can set it later.
- **Case:** two letters are the same if their upper case is, as in a regular expression with the flag `i`. The VM has older tables than JavaScript for `toUpperCase` too: 234 letters after 127 differ (Dart 3.14.3 compared with Node 26.5.0), such as the Georgian ones and `\u019b`. For these the case counts on the VM. The scenario `glob` leaves them out.
- **White space around a pattern** does not count. For Dart that includes U+0085, for JavaScript it does not.
