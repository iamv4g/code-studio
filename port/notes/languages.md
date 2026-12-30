# common/languages

- **A `LanguageConfiguration` has no two ways to say one thing.** `lineComment` is always a `LineCommentConfig`, never a string, and `docComment` is not in a `__electricCharacterSupport`. Whoever reads a configuration from JSON converts it. `ExplicitLanguageConfiguration` is left out: every member is a named parameter that may be null.
- **What is missing has a default where upstream treats both alike:** `noIndent` and `offSide` are false, the end of a `DocComment` and the `appendText` of an `EnterAction` are empty, `removeText` is 0 and `notIn` is an empty list. The others are null.
- **The rules are `RegExp` without `global`.** Upstream sets `lastIndex` to 0 before each test, which is what `hasMatch` does.
- **`ScopedLineTokens.getWordScope` takes the word definition**, upstream the service that knows it. Its only caller, `model/tokens/tokenizationTextModelPart.ts`, has the service.
- **A line without tokens** gives a `ScopedLineTokens` up to the end of its text. Upstream has `undefined` as its end, and `NaN` as its length.
- **`BracketKind` is a sealed class with one subclass for each side**, so that `isOpeningBracket` is left out. `closes` does not compare the configurations: a bracket is only in the sets of its own.
- **`OnEnterSupport` does not write into the configuration.** Upstream's constructor sets `brackets` of the object that it is given to `()`, `{}` and `[]` when it has none. `ResolvedLanguageConfiguration` gives it the configuration itself, and only then makes the other supports from it. So a language with `indentationRules` or `onEnterRules` but without `brackets` also has these three as its auto closing and surrounding pairs, as electric characters and as brackets. The constructor of `ResolvedLanguageConfiguration` puts `OnEnterSupport.defaultBrackets` into the configuration in this case, before it makes anything from it.
- **Lower case is that of the SDK**, as [base.md](base.md) says. `RichEditBrackets` and `BracketElectricCharacterSupport` compare brackets in lower case, so that on the VM one with a sigma at its end, such as `ΤΕΛΟΣ`, has the electric character `σ` and not `ς`, and `İF` is equal to `if`.
- **`OnEnterSupport` does not catch the errors of `RegExp`.** The text of a bracket is escaped, so that there are none.
- **The search for brackets takes a part of the line first**, and a longer one if it needs it. The callers go from bracket to bracket, each time with the range up to the end of the line. Upstream takes the whole range, which costs V8 nothing, and keeps the reversed line for the next call. In Dart a substring is a copy, so that the time would grow with the square of the length. A bracket is never longer than the pattern of the expression, which says how much of the text a match needs. The expressions must therefore only have the texts of brackets, escaped and perhaps between `\b`, as those of `createBracketOrRegExp` and of `BracketTokens`.
- **What to look for in code that goes through a line from bracket to bracket:** a `substring` in the loop, also one that a getter makes, such as `lineContent` of a part of a line (`sliceZeroCopy`, `ScopedLineTokens`). Upstream does it freely, because a substring of V8 is no copy. Read such a text once for each line, and take only a part of the rest. A test needs a line of 200000 brackets and a part of it that does not start at 0: `substring(0, length)` returns the same string in Dart, so that a whole line shows nothing.
- **`findPrevBracketInRange` keeps U+FEFF and surrogate pairs.** Upstream decodes the reversed line with a `TextDecoder`. That drops a U+FEFF at the end of the line, so that a search in this line looks one place too far to the left: it misses a bracket at the end of the range, finds one before its start, or gives a column too much. And it turns each surrogate pair into two U+FFFD, so that a bracket that has one is equal to any other pair. The scenario `languageBrackets` leaves both out of its texts.
- **`clampedSubstring` of `core/clamped_substring.dart` is `substring` of JavaScript**, for offsets of tokens that may be older than their line.
- **The two settings for brackets only take pairs of two texts**, and drop anything else. Upstream also takes a pair of other values, such as `[1, 2]`. In `editor.language.brackets` it makes each call of `getLanguageConfiguration` throw a `TypeError`, in `editor.language.colorizedBracketPairs` what looks for these brackets: `getBracketRegExp`, `BracketTokens.regExpGlobal` and the `FastTokenizer`.
- **`IConfigurationService.getValue` returns an `Object?`.** Upstream has a type parameter that nothing checks. The value comes from a file that a user writes, so that the one who asks has to look at it. `platform/configuration/common/configuration.dart` has only what the editor needs so far.
- **An empty `autoCloseBefore` counts as none** when configurations are joined, as upstream, so that the default stays.
- **`ResolvedLanguageConfiguration.getWordDefinition()` is the getter `wordDefinition`**, because a `RegExp` of Dart needs no `ensureValidWordDefinition`. Its `autoClosingPairs` are made once, upstream with every call.
- **`modesRegistry` has "Plain Text" without a translation**, and it does not register the default settings of `modesRegistry.ts` yet, such as `editor.insertSpaces` for Go and YAML.
- **The optional members of a tokenizer are not optional.** `createBackgroundTokenizer` returns null for the default one, `backgroundTokenizerShouldOnlyVerifyTokens` is false, and `reportMismatchingTokens` can do nothing.
- **The global `TokenizationRegistry` of `languages.ts` is `tokenizationRegistry`**, because the class has the other name.
- **A line comment that is an empty text is no line comment.** Upstream takes a text or an object, and leaves an empty text out, but not an object with an empty `comment`. Dart only has the object, `LineCommentConfig`, so that the code which reads a configuration from a file has to turn an empty text into null.
- **`modesRegistry.registerLanguage` ends each registration once.** Upstream removes the definition again with each `dispose`, so that a second call ends another registration of the same definition. Two `const` definitions with the same members are one object in Dart: of these, the first in the list goes, which only changes the order.
- **`tokenizeLineToHTML` is `ColoredLineWriter.write`,** which writes into the text that `getRichTextToCopy` makes, takes the signs between two that need a change at once, and makes the tag of a color once for a copy. A carriage return becomes `&#8203;`. Upstream leaves the semicolon out, so that a digit behind it becomes a part of the number, and a semicolon behind it is lost. No line of a text has a carriage return, so nobody saw it. Tokens that end behind the text, as those of an older text do, end with it here; upstream writes `&#00;` for what is not there. `_tokenizeToString` is `tokenizeWith`, which has the tokenizer in front.

## The languages of an application (`services/language*.ts`)

- **`hasRequestedRichLanguageFeatures` is not in upstream.** A tokenizer that comes after the first text of its language would never be made otherwise, see [coloring.md](coloring.md#in-the-editor).
- **`LanguageService` is a `LanguagesRegistry`,** which upstream has as a member and passes each question on to.
- **The files of the languages belong to their registry.** Upstream has one global list, so that a second registry clears what the first has. `configuredAssociations` of the registry takes what the user has set, in place of functions for the global list, and tells of the change by itself.
- **What the user has set wins also for a first line.** Upstream has this rule for names only; its settings cannot say a first line.
- **`guessLanguageIdByFilepathOrFirstLine` gives null for a file that it does not know,** where upstream has `'unknown'`. Whoever ports `getIconClasses.ts`, `textResourceConfigurationService.ts` or `goToDefinitionAtPosition.ts` has to know it: the last two pass the word on as if it were a language. `getMimeTypes` is left out: only the tests of upstream call it.
- **The languages are put together when somebody asks for them.** An application registers one after the other, and upstream goes through all of them each time.
- **A codec has room for 254 languages,** which is what a token can hold. A language beyond that counts as unknown in a token. In upstream its number runs over into the kind of the token: number 258 has the brackets of number 2, and its text counts as a comment.
- **Names and endings are compared in the lower case of the SDK.** Upstream compares them without regard to case after it has put the path into lower case. It differs only for letters whose lower case is another one here, see "Lower case" in [base.md](base.md): the port finds a name with `İ`, which upstream misses, and on the VM a name with a capital sigma at the end of a word misses a file that has `ς` there.
- **An ending is looked up by its length,** only for the lengths that are registered, the longest first, so that it takes as long with a thousand languages as with a few. Upstream compares the name with all of them.
- **`warnsOnOverwrite` warns when a file gets another type (`mimetypes`) than before,** which is mostly another language. Upstream compares with everything that wanted the file until then, so that the same type can warn several times, and does not see that `.x` and `.X` are the same files. The warnings come when somebody asks for a language.
- **What an application cannot mean is not registered:** an empty type of file is left out, which upstream has as one of the language. The lists that the registry gives cannot be changed; upstream gives its own.
- **A registry without `modesRegistry` has only its own languages.** Upstream uses it in tests, and takes in those of the global one as soon as dynamic languages are set.
- **The languages are in the order in which they came.** In upstream ids that are whole numbers come first, as in any object of JavaScript.
- **The warning for two equal expressions for a first line is left out.** Upstream compares the objects, which are never the same.
- **A file without an address is plain text, also if its first line says more,** as upstream.
- **A language that has gone stays until the next change,** as upstream: `modesRegistry` tells of new ones only.
- **`instanceCount` is left out.** Upstream counts for its tests, which look for leaks.

## Selectors and the registry of the providers

- **A `LanguageSelector` is a `LanguageFilter` or several of them as `LanguageFilters`.** A plain language id of upstream is `LanguageFilter(language: id)`. An empty text counts as not given, as in a filter of upstream. For texts whose language is itself empty or `*` a plain string of upstream gives something else: `''` fits an empty language, and `'*'` has the score 5 for the language `*`, where the filter has 10. No language has such an id. `score`, `isExclusive`, `isBuiltin` and `languageIds`, which stands for `selectLanguageIds`, are members of the selector. The address and the type of a notebook come together as a `NotebookInfo`, because one without the other has no meaning.
- **Not ported:** `targetsNotebooks` and `hasForResource`, which no file in scope calls.
- **`allNoModel` and `registeredLanguageIds` keep the order of the registration.** Upstream gives the order of the last question. No file in scope depends on it.
- **All exclusive providers that fit stay, the last registered first.** Upstream keeps one of them, and which one depends on what it was asked before: with two for the same file it answers with the older one when asked at once, and with the newer one after a question for another file (run in Node with upstream's own class). An application registers two of them when two editors show choices of a snippet for the same text; the port asks both. With one exclusive provider the answer is upstream's. If both cursors stand at the same place, the same choices come twice, because `suggest.ts` does not compare the items of two providers (upstream's own `provideSuggestionItems` lists `one`, `one`, `two`, `two` for two providers with the choices `one` and `two`). The place to avoid that is the snippet controller, when it is ported, and not the registry.
- **A text that is opened again with another size gets a new answer.** Whether a model is synchronized never changes, but a file that is closed and opened again has the same address and language and can be too large now, or small enough. Upstream does not compare `shouldSynchronizeModel` with that of its last question, and so answers as for the model before: a provider without `hasAccessToAllModels` gets the text that is too large, or none gets the one that is small enough. Run in Node with upstream's own class, with a control that asked first.
- **The lists cannot be changed, and a later registration does not change them.** So `all`, `ordered` and `orderedGroups` give the same list again until something changes, and for the texts that were asked for last. `getLinks.ts` and `inlayHints.ts` reverse the list that they get; their ports take `reversed`.

## Providers

- **A provider is a contract with all of its members, and a mixin has those that are optional upstream.** A provider takes the mixin, or writes every member itself:

  ```dart
  class Signatures
      with SignatureHelpProviderDefaults
      implements ISignatureHelpProvider {
    @override
    List<String> get signatureHelpTriggerCharacters => const ['('];

    @override
    ProviderResult<SignatureHelpResult> provideSignatureHelp(...) => ...;
  }
  ```

  A member that comes later goes into the mixin, so that nothing changes for who uses it. A provider without optional members has no mixin.
- **What is missing is null only where a reader does something else without it.** Otherwise it has a default: the trigger characters of `ISignatureHelpProvider` are empty lists, and `onDidChangeInlineValues` is an event that never fires.
- **An empty text counts as missing for some readers,** which ask `if (text)` or `text ||` upstream: `CompletionItem.sortText` in `suggest.ts`, `DocumentSymbol.containerName` in `outlineModel.ts`, the `resultId` of semantic tokens in `documentSemanticTokens.ts` and `getSemanticTokens.ts`, `CodeAction.disabledReason` in `codeAction.ts`, and `Rejection.reason` in `rename.ts`. Their ports must ask for both, not only for null.
- **A method that is optional upstream is a getter with a function or null**, not a method with an empty body: `suggestController.ts`, `codelensController.ts`, `rename.ts` and `format.ts` ask whether it is there before they do anything. This is not so for `createBackgroundTokenizer` of a tokenizer: there a missing method means the same as the answer null. Nor is it so for what the editor only tells a provider, for `getAdditionalMenuItems` and for `provideDocumentPasteEdits`: nothing happens without them, so they have a body that does nothing.
- **A context with one member is a parameter.** `HoverContext` is `verbosityRequest` of `provideHover`, and `ReferenceContext` is `includeDeclaration` of `provideReferences`, which comes after the token here.
- **A hover has no type parameter**, because no file in scope uses another type than `Hover`. `HoverVerbosityRequest.previousHover` is the object that the provider gave, so that a provider can extend `Hover` with data of its own.

## What is found at a position

- **A hover without a range is about the word at the position, and who asks for hovers has to work that out.** Upstream's `getHover.ts` drops such a hover, and only `standaloneLanguages.ts`, which is out of scope, writes the word or the position into the object before. The port of `getHover.ts` must do it, and keep the range beside the hover: a copy would not be the object that the provider gave.
- **`SignatureHelp.copyWith` is for `parameterHintsModel.ts`**, which copies the help when the user goes to another signature. Its `{ ...hints, activeSignature }` keeps what a provider has added; here a subclass overrides the method for that.
- **The providers of places give a list of `Location`**, also for one place. Upstream has `Location`, `Location[]` and `LocationLink[]`, and `goToSymbol.ts` makes one list of them. `LocationLink` extends `Location`, and `isLocationLink` is `is LocationLink`. Upstream does not count a link without both optional ranges as one, but then `goToCommands.ts` takes `range` in both cases.
- **A highlight without a kind is one that is read.** The comment of upstream says that it is `Text`, but `getHighlightDecorationOptions`, the only reader, paints it like `Read`.
- **A text for the user is a `MarkupContent`:** a `PlainText` or a `MarkdownString`. Both have a `value`.
- **The label of a parameter is a `ParameterName` or `ParameterOffsets`**, upstream a string or two numbers. The offsets are an `OffsetRange`, which refuses an end before its start. Upstream then shows a part of the label twice.
- **`SignatureHelpResult.dispose` does nothing.** A provider that has something to free extends the class.
- **`DocumentSymbol.isDeprecated` stands for `tags`**, whose only value is `Deprecated`.
- **`SymbolKind` has `label`, `icon` and `ariaLabel(name)`** for `symbolKindNames`, `SymbolKinds.toIcon` and `getAriaLabelForSymbol`. The icons are named by their id, because `codicons.ts` is not ported. Its `index` is the number of upstream. That of `SignatureHelpTriggerKind`, `CodeActionTriggerType`, `InlayHintKind`, `InlineCompletionHintStyle` and `StructuralDiffClassification` is one less, because these start with 1 there. No file in scope uses their numbers.

## What a text shows

- **What comes in long lists is small and flat:** links, colors, folding ranges, code lenses, inlay hints and semantic tokens. No element has a closure, and no constructor copies a list.
- **`CodeLens` and `InlayHint` can change where upstream writes them.** The editor moves the range of a lens with the text and sets its command, and it takes over what `resolveInlayHint` adds with `InlayHint.update`. So the provider sees its own object in the next call, as upstream, and no list is made again.
- **An inlay hint has its text or its parts in one field.** `parts` makes a list for a text, which upstream also does when it renders the hint. `inlayHintsController.ts` keeps the index of a part while the hint is resolved, and takes the whole text for any index if the label is one then: `partAt` does so.
- **A `DocumentLink` has its target in one field, a string or a `ResourceUri`.** `links.ts` treats the two in different ways, so `url` and `uri` tell which it is.
- **`FoldingRangeKind` is an extension type over its text.** `fromValue` has no place then: two kinds with the same text are the same.
- **`onDidChangeInlayHints` is null without an event**, unlike the events of the other providers: `inlayHints.ts` leaves out a provider that has neither hints for a text nor an event.
- **`CodeLensModel.isDisposed` of `codelens.ts` depends on a missing `dispose` upstream:** it stays false if no list of a provider has one. Here each list has one, so that a disposed model says so. This is what upstream does for a list with `dispose`.
- **A `Command` does not change.** `codeActionController.ts` writes into the arguments of one, that of `inlineChat.start`. Its port must make a new command, because the list can be `const`.
- **`Command.is` is a type test.** `inlayHintsController.ts` asks it about a member that is a `Command` or null, and `inlineCompletionsSource.ts` about each value in a completion that it writes into the log, where it puts only the id of a command.
- **The events have no value.** Upstream's `Event<this>` of folding and code lenses gives the provider, which no reader takes.
- **`SelectionRange` is a `Range`**, its only member, and `FoldingContext`, which is empty, is left out.
- **What a provider changes is a `TextReplacement`** of `textEdit.ts`, the same range and text as the `TextEdit` of `languages.ts`. That one also has `eol`, which only the formatting of a text reads, and there the last one counts for the whole text.
- **`DocumentColor` has the four numbers of upstream's `IColor`**, because `EditorColor` has whole numbers and would round what a provider gives and gets back.
- **The changes of a structural diff are `RangeMapping`s**, from which `structuralDiff.ts` makes its `DiffTextChange`s. `StructuralDiffContext`, whose only member they are, is a parameter. `isTest` stands for the tags, whose only value is `Test`.

## What changes a text

- **A `CompletionItem` is one flat object that does not change.** Upstream has a label with three texts, a range of two ranges, and flags in a number; the lists are long. `suggest.ts` writes a missing range and `sortText` into the item: its port keeps them in its own item beside it. So a provider can give the same `const` items each time.
- **`resolveCompletionItem` gives the whole item**, made with `copyWith`, and the port of `suggest.ts` then takes it in place of the old one. Upstream copies the members of the answer into the item, so that an answer can be a part of one there. Such an answer needs a label, a kind and a text here anyway.
- **The label counts as a plain text if `labelDetail` and `labelDescription` are both null.** Then the list shows `detail` at the end of the line, as upstream for a label that is a string. Who has a label with neither, but does not want that, gives an empty text for one of them.
- **`CompletionItemKind` has `label`, `icon` and `fromName`** for `CompletionItemKinds`. Its `index` is the number of upstream, because `suggestMemory.ts` stores it. `fromName` has no strict form, which no file in scope uses.
- **A snippet is a text with `insertAsSnippet`**, in all types that insert something. Upstream has a flag in one of them and an object with the member `snippet` in the others. `provideInlineCompletions.ts` writes the closed brackets into that object, which is the one of the provider; the text here cannot change.
- **What a provider of inline completions is told are methods that do nothing by default**, not functions that can be null: nothing happens without them. A provider with items of its own declares the parameter `covariant`, so that the contract needs no type parameter.
- **`handleRejection`, which upstream calls outdated, is left out:** `handleEndOfLifetime` tells the same with `InlineCompletionRejected`. So is the number beside `PartialAcceptInfo`. `LifetimeSummary` is left out too: these are figures about the use of the editor, and no file in scope reads them.
- **An `InlineCompletion` has a text, a hint or another place**, which an assertion checks. Upstream finds out when the answer arrives, writes an error into the log, leaves this one out and shows the others. The port of `provideInlineCompletions.ts` must do so too, because a release has no assertions.
- **`suppressSuggestions` and `showInlineEditMenu` can be null**, because the settings of the editor or the way the completion is shown decide then.
- **`ResourceTextEdit` and `ResourceFileEdit` stand beside `WorkspaceEdit`** and are sealed. Upstream has interfaces of the same members in `languages.ts` and these classes in `bulkEditService.ts`, which makes one of the other. `ICustomEdit` is left out: that file throws for one.
- **A rename provider answers with a `WorkspaceEdit` or a `Rejection`**, and with a `RenameLocation` or a `Rejection` for a position. Upstream has a `rejectReason` in each of them, and then nobody reads the rest.
- **What a formatter gives is a `FormattingEdits`**: the changes, and once beside them the end of line. Upstream has `eol` in each `TextEdit`, and `formattingEdit.ts` takes the last one for the whole text. The port of `format.ts`, which puts the answers for several ranges together, must keep the last one too. An answer can have an end of line and no changes, so `edits.isEmpty` alone does not mean that there is nothing to do.
- **`CodeAction.kind`, `CodeActionContext.only` and the kinds of a provider are `HierarchicalKind`s.** Upstream has strings there and makes the kinds from them at each use. An empty string means there that an action has no kind: here that is null.
- **`CodeAction.diagnostics` are the ranges of the markers**, because the light bulb reads nothing else of them. When `markers.ts` is ported, its marker can be a `Range`, as it is in upstream.
- **`CodeAction` does not change.** The item that has the action takes a copy, with the edit that `resolveCodeAction` finds, or with the markers for "fix all".
- **The `extensionId` of a provider is a string.** Upstream has an `ExtensionIdentifier`, and `format.ts` compares two without regard to case, so that a formatter is not listed twice. Its port must compare them in lower case.
- **`HierarchicalKind` is an extension type over its text**, so that `==` compares the text, for which upstream has `equals`. `append` takes one part, which can have dots.
- **What is pasted and what is dropped have one base, `DropOrPasteEdit`**, because `edit.ts` treats them alike. Only a pasted edit must have a kind. `yieldTo` has `DropYieldToKind`s and `DropYieldToMimeType`s, which upstream tells apart by the member they have.
- **`copyPasteController.ts` writes the text that `resolveDocumentPasteEdit` finds into the edit.** It made that edit itself as a copy, together with the provider. Its port keeps what was found beside the edit, which does not change here.
