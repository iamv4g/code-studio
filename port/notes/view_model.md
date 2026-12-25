# common/viewModel, common/viewLayout and modelLineProjectionData.ts

## Lines and their projection

- **`ModelLineProjectionData` has one list of `LineInjection`**, each an offset with its options. Upstream has two lists of the same length that are null together. A line without injected text has an empty list.
- **The decorations of injected text are a method of the projection data**, `getInlineDecorations(baseViewLineNumber)`. Upstream has a class `InjectedTextInlineDecorationsComputer` with a context of five functions, which gives it the fields of that object. The number of the first line in the view is all that is not in it.
- **`getInjectedText` returns the options** of the text at a place, upstream an object `InjectedText` around them.
- **An injected text can stand one behind the end of its line.** With `\r\n` an edit can leave the end of a decoration between the two characters, in upstream as here. The text of its `after` is then shown at the end of the line, as in upstream, where `substring` cuts what is too far. Its style begins and ends one character late, also in upstream. Neither shows the `before` of a decoration that begins there, nor the `after` of one that is empty: a line is only asked for the decorations up to its end. An edit that joins the line with the next brings the place back into the text.
- **Two decorations that start in one place can come in another order than upstream when lines are hidden.** Both sort them by the id then, as a text, so that `b;10` comes before `b;9`. The ids can differ by one, because upstream tracks the start of the viewport before there is one, the port from the first one on. The views sort them again by what is drawn. Only the minimap does not when they have the same `zIndex`: it shows the color of the last one. That is the one made last, except where the ids get one more digit, in both editors. The scenario `viewModel` lets upstream begin as late as the port, and compares the ids.

- **`ModelLineProjection` is a sealed class**, upstream an interface with a function that makes it. A line that is folded away, a `HiddenLineProjection`, only has its number of lines, which is 0. All else is in `VisibleLineProjection`, so that asking a hidden line does not compile. Upstream throws an error for most of it, and gives an answer without a meaning for the rest.
- **A projection does not change.** `copyWith(isVisible: ...)` gives the line shown or hidden. Upstream has `setVisible`, which changes some objects and returns others.
- **`getViewLinesData` returns the lines.** Upstream fills a list from a place on and skips those that are not `needed`; the caller does that here.

## Where a line is wrapped (`monospaceLineBreaksComputer.ts`)

- **There is one algorithm, which computes the breaks anew.** Upstream has a second one that begins from the breaks of the width before. VS Code never runs it: it does so only when `getLineInjectedText` gives null, and the text model gives an empty list (`viewModelLines.ts:329`, `textModel.ts:1855`). Only the tests of upstream reach it, and they pass here. It is also not always right: run in Node on random lines, it differs from a fresh computation in 61 of 115225 lines with tabs, where it adds an empty line at the end, in 1 of 5 lines with control characters, and in some lines without either, such as `a힯` at 1 column. IntelliJ IDEA computes all wraps anew too when the width changes.
- **`addRequest` takes the old breaks all the same**, because the computer of the web view may use them. Here they change nothing, and a test goes through all pairs of some widths.
- **A line that has only characters of one column behind its indentation** is wrapped by `_wrapNarrow`. A column follows there from an offset, so that each break is searched backwards from the end of the line in the view, and a line that fits needs no search. All other lines go through `_wrapAny`, which takes one character after the other as upstream does. The scenario `lineBreaks` compares both with upstream.
- **A surrogate pair at the start of a line** has no kind here, whole or half, as in all other places. Upstream gives it the kind of the code unit behind its first half. That shows only in broken text, or when one of the options for the characters to break at has a character outside of the BMP.
- **The widths of the font are rounded to 24 bits.** Those that VS Code measures stay as they are, because the width of 256 characters is a whole number of pixels there (`charWidthReader.ts`). With a width such as 7.2 the sums of upstream are inexact, so that 100 characters may not fit into 100 columns. The two widths are rounded each for itself. So 21.6 is no longer exactly 3 times 7.2, and a line of such characters that just fits can be broken where upstream does not, or the other way round behind a tab; with 1, 2 or 4 times it cannot happen. The scenario has only widths whose sums are exact.
- **With a font that is not measured no line is wrapped for its width,** also not with injected text. Upstream takes a limit of 0 pixels there. With `FontInfo.unknown()` all characters have no width either, so that it wraps nothing. It does so only in a font that has some size or width but none for half a cell, which no view has: where VS Code cannot measure a width it takes 5 pixels (`fontMeasurements.ts`).
- **A tab is computed in pixels, whose sums are exact, and not in columns.** Where a wide character is no exact number of columns wide, such as 12 pixels beside 8.4375, upstream adds up inexact columns. Then the last digit decides whether a line that just fits behind a tab is broken, or whether a tab at a tab stop is as wide as nothing. All 1200000 lines of a run with 200000 inputs, with widths of this kind and tabs, were also computed with the algorithm of upstream in whole parts of a pixel. The port gave the same in each. That check is not in the repository. Upstream gave something else in 633: another place to break in 626, and only another column in 7. 165 of them have injected text, 138 others `wrapOnEscapedLineFeeds`, and all have a tab. In the scenario fonts of this kind therefore get no tabs, and a test in `monospace_line_breaks_computer_test.dart` has them.

## The lines of the view (`viewModelLines.ts`)

- **`LineProjections` holds the lines in blocks of about 256,** each with the number of its lines in the view. Upstream has a list of all lines and one of their sums (`ConstantTimePrefixSumComputer`), which it copies or computes anew behind each edit. Here an edit concerns one block and the starts of those behind it, and hidden lines are skipped by whole blocks. A random test compares it with a plain list.
- **`ViewModelLinesFromProjectedModel` is the `ICoordinatesConverter` itself.** Upstream has a class `CoordinatesConverter` that passes each call on.
- **`WrappingSettings` is one value** for what upstream passes as six parameters. `wrapOnEscapedLineFeeds` is part of it, so that a change applies at once. Upstream reads it only when the view model is made.
- **When a file is opened without wrapping, no line is asked for its breaks,** unless a text is injected into it. Which lines have injected text is asked for once for the whole text.
- **`belowHiddenRanges` without a visible line below gives the end of the last visible line above.** Upstream runs past the end of its lines there and throws a `TypeError`: run in Node with 4 lines of which 3 and 4 are hidden, for the place 3:1. No user gets there. Only the start of a decoration of whole lines is asked in this way, and decorations are read up to the last visible line, so that one below it never comes. The scenario leaves this case out, and a test has it.
- **The guides of the brackets keep the rule of [model.md](model.md)** for the last line that is asked for, also in the first line of a folded region and in a wrapped line that goes on below the window. The scenario gives upstream this rule.
- **The guides of the indentation belong to the line that is asked for, whichever is the first.** Upstream gives the last part of a wrapped line that has no indentation the guides of the whole line when it is the first line asked for, and none when a line before it is asked for too. It also finds the parts of a wrapped line from positions in the text, so that it miscounts the lines in which only injected text stands, and all lines below have the guides of another one. The scenario shows both, and asks upstream in a way that avoids them.
- **From a line to one before it there are no lines.** Upstream's `getViewLinesData` gives the first line then. No caller asks for it.
- **`onlyMarginDecorations` holds with hidden lines too.** Upstream does not pass it on there. No caller in the editor asks for it with this class.
- **Lines that are made anew stay hidden or visible as they are.** The width and the size of a tab only change how a line is wrapped. Upstream hides anew what the regions cover, and an edit can have moved a region to a line that it does not hide. Then upstream hides the line above a region that was deleted with it or joined to it, and it shows the lines of regions behind two that lie over each other. It ends when folding sets other regions, 200 ms after the edit or later. Here the lines tell what is hidden, and only if they have not heard of the last edit yet, the regions do.
  - How a user gets there, seen in VS Code 1.151.1: word wrap is on, three regions are folded, and a deletion from the end of the line above the first to the last line of the second leaves less than 100000 lines. The line numbers become narrower, so that all lines are wrapped anew. For about 250 ms the third region is open and the line of the cursor is gone. The same without wrapping when the size of a tab changes at that time. With 100010 lines left, or without another tab size, nothing of it is seen.
  - The regions alone cannot tell which line was visible: also the formatter moves the start of a region behind column 1, and there no line above has joined it. `view_model_lines_test.dart` has six such edits, each run in upstream too, and random ones. The scenario sets the regions again before it changes the size of a tab or the width.
  - **`setHiddenAreas` with the regions that are there already hides and shows lines, if they do not agree with them.** Upstream does nothing then. Text `a`, `f {`, `  y`, `}`, `e` with line 3 folded: paste `  w` and a new line from the end of line 2 to the start of line 4, and undo it before folding has looked at the text. The region is back at line 3, but line 4 is hidden too, and folding gives the same region. Seen in VS Code 1.151.1 with an undo at once and one after 50 ms: the `}` was still gone after 6 seconds, when the test ended the wait with another size of a tab, which showed it again. With an undo after 1500 ms all lines were there 300 ms later, unfolded. The scenario gives upstream the same rule. `ViewModel.setHiddenAreas` has the rule too, where upstream returns early for the same regions unless it is told to go on.

## Who hears of a change (`viewModelEventDispatcher.ts`)

- **`collectViewEvents(change)` stands for `beginEmitViewEvents` and `endEmitViewEvents`,** which upstream calls in a `try` and its `finally`. The end cannot be forgotten, also when the change throws. The scenario `viewModelEvents` compares what is told, in which order and with which errors.
- **The class of an event is its kind.** Those that hand on an event of the text model are `OutgoingModel...ChangedEvent`, because the event inside has the name without `Outgoing`. So is `OutgoingViewZonesChangedEvent`, beside the event for the parts of the view.
- **Two events of the focus of the widgets in one stay an event of the widgets.** Upstream makes a `FocusChangedEvent` of them, that is of the focus of the text. The editor cannot show it: `FocusTracker` tells that the focus is gone only from a timer, so that two changes never come in one. There is no fault in VS Code, only a class that can be told wrong here.
- **To add a part of the view twice is an assertion that fails.** Upstream writes a warning and tells it everything twice after that, as the port does without assertions.
- **As upstream:** an error in a part of the view ends the events of this change for the parts behind it. What has come in meanwhile, and the events for the others, wait until something is sent again.

## The view model (`viewModelImpl.ts`)

The scenario `viewModel` edits, folds, scrolls and changes settings, and compares all events and all that a view asks for. It gives upstream the rules under "Where it differs".

How it is written:

- **The options that it reads,** beside those that the lines, the layout and the cursors read, are `allowVariableFonts`, `allowVariableLineHeights`, `cursorSurroundingLines` and `stickyScroll`. Of `stickyScroll` there are `enabled` and `maxLineCount`.
- **`BatchChanges` is a function,** upstream an interface with this one method. `batchEvents` and all changes of the cursors go through it.
- **The regions of each source of hidden lines are a map from the source to its ranges.** Upstream merges them itself (`HiddenAreasModel`); here `setHiddenAreas` of the lines joins them in any case.
- **`setViewport` takes only the first line,** the one of its three numbers that upstream reads.
- **`getPlainTextToCopy` gives the ranges with their texts.** Upstream gives a text or a list of texts, and the ranges beside it.
- **`ViewState` has no form of older versions.** Upstream reads states without `firstPosition`, which VS Code stored years ago.
- **Not here yet:** `getRichTextToCopy` comes with the views, and the data of the minimap with the minimap. Upstream's `MinimapTokensColorTracker` tells of new colors of the tokens; without it the view model listens to `tokenizationRegistry` itself. That is the same event at the same time.

Where it differs:

- **Any line that is wrapped anew makes a `ViewLineMappingChangedEvent`.** Upstream remembers only what the last changed line said, and it takes them from the bottom up: an edit at lines 1 and 3 that gives only line 3 one more line in the view sends no such event (run in Node). `viewZones.ts` moves the zones at this event only. In VS Code 1.151.1 no wrong picture was found: code lenses set their zones anew after each change, and the zone of a comment stayed at its line.
- **A changed option applies at once and everywhere.** Upstream reads `allowVariableLineHeights` and `allowVariableFonts` once for the events of the text and each time in other places, and keeps the decorations that it has read for the view. So a change of the setting, or a screen reader that is turned on, holds for a part of the lines only. In VS Code 1.151.1 a line with a height of its own kept it for 2 seconds after `editor.allowVariableLineHeights` was turned off, and had the usual height when the file was opened again.
- **When all lines of the view are gone, the line that is shown instead is told.** They can only all go when line 1 is hidden, as in a diff that hides what is the same: select all and type. Upstream shows line 1, but its layout still counts no line: the content is one line too low and the first line of the view is 0 (run in Node). Here a `ViewLinesInsertedEvent` follows.
- **`setHiddenAreas` changes nothing if the same lines stay hidden.** Upstream then still puts the first line that the view has told it where that line was, if it is told to go on: a zone of 57 pixels that has come above it since moves the view from 190 to 247 (run in Node).
- **Regions that would hide all lines hide none, and nothing changes if none was hidden.** Upstream shows all lines too, but says that they have changed, the first time and each time that it is told to go on. The diff of two files that are the same asks for such regions.
- **`visibleRanges` and what is told to the text are the lines that are visible.** Upstream takes the regions, which an edit can have moved away from the hidden lines, and leaves out an empty line at the end that follows hidden lines.
- **A change of `readOnly` and `renderValidationDecorations` in one tells once that the decorations have changed,** upstream twice.

## The decorations of the view (`viewModelDecorations.ts`)

- **While the view scrolls, the inline decorations of a line are kept,** with the wider range that a scroll reads. Upstream finds them anew for each viewport. The lists are shared by the viewports, so nobody may change them. What is not kept, because it can be another in the next viewport:
  - the first and the last line of a viewport: what they have depends on its columns and on hidden lines above it;
  - all parts of the line of the text with which the viewport ends. What begins behind the viewport is not read, but can be in these parts: a decoration of the whole line, and one in hidden lines below, which the view has at the end of that line, before a text that is injected there;
  - all new lines of a viewport with a decoration that is hidden in comments or strings: the tokens change without a reset.
- **All else is as upstream,** also that a scroll reads one viewport more on both sides. `reset` stands for the three methods and `dispose` of upstream, which do the same.

## How a line is drawn (`viewLineRenderer.ts`)

- **`RenderLineInput.render()` gives a `RenderedLine` without HTML**: its parts, each with the text as it is shown, its class names and its width where it has one, and the `CharacterMapping`. A view that draws by itself takes these. `toHtml()` in `view_line_html.dart` writes them as HTML for the views that need it. Upstream has one function that does both. The scenario `viewLineRenderer` compares the HTML and the mapping, and so all of it.
- **Half of a surrogate pair is replaced by U+FFFD in the text of its part**, also when two tokens divide the pair. Upstream leaves that to the decoder of its `StringBuilder`; Flutter would replace the whole part.
- **With `stopRenderingLineAfter` 0 nothing is drawn.** Upstream throws for some lines with control characters, and for others says that the end of the line is in part 65535. A limit also cuts the indentation of a wrapped line, which upstream draws in full.
- **`CharacterMapping` has three numbers of 32 bits for each character**, upstream 16 bits for the part and for the offset in it. A line without a limit can have more than 65535 characters in one part from right to left.
- **A decoration that stands before a full-width character takes no cells itself.** With `fullwidthCharacterWidth` set to `twoCells` upstream gives the empty part of a `before`, `after` or `widthOnly` decoration the width and the class of the character behind it, so that two empty cells are shown: `a漢` with such a decoration at column 2. For `widthOnly` this width takes the place of its own one, so that injected text with `widthInEm` is not as wide as the line breaks count. The scenario takes both off from its empty parts.
- **`DomPosition` is `PartPosition`**, and `getDomPosition` is `getPartPosition`: a part need not be an element of a page.
- **`ForeignElementType` is two flags**, `hasForeignElementsBefore` and `hasForeignElementsAfter`.
- **The lists of the caller stay as they are.** Upstream sorts the selections in place.
- **Each character asks for one selection at most upstream**, so that empty selections before it could hide the next. The view gives only those that have characters, and the result is the same for them.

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

## Where the lines are (`lineHeights.ts`, `linesLayout.ts`)

- **`LineHeightsManager` keeps one range for each decoration that gives lines a height.** From the ranges it computes the parts of the text with one height when somebody asks, and finds a line among them by a binary search. Upstream has an object for each such line, and moves all behind an edit. A decoration over 100000 lines is one range here. The parts with one height move with the lines too. They are computed anew only when an edit takes away the last line of one of them or lines of two, puts lines right behind the end of one into a lower range that goes on, or changes a height.
- **Each line has the right height. Upstream gives some lines a wrong one** until their heights are set again. This is a deliberate difference, decided on 2026-12-25. Upstream's whole view model has the first case too, run in Node. In VS Code 1.151.1, with heights that a rule for tokens gives, the picture was right in it, near the edit and 1500 lines behind it. Read, not run: such a height goes away before the view model hears of the deletion (`_emitContentChangedEvent` of `textModel.ts`), so that at most the last deleted line has one, where a token was deleted in part. A decoration with `lineHeight` keeps its height until then. An application that uses Monaco can set one; the API for extensions passes on no `lineHeight`. Run in Node with a default height of 10:
  - *Lines are deleted, one of them with a height of its own, but the last one without:* upstream takes the next line with a height for a deleted one too (`_doLinesDeleted`). Line 5 with 20 and line 20 with 30, lines 4 to 8 deleted: it has 30 for line 4 and the default for line 15. Right are 20 and 30, and up to line 25 it is 10 pixels short. The view model sets only the heights of the last line before the edit again, which does not repair line 15.
  - *Decorations come together on one line by a deletion:* lines 3 to 5 with 50 and line 5 with 20, line 5 deleted: upstream has 50 for line 5, right is 20. Line 5 with 20 and line 6 with 30, line 5 deleted: it has 20, right is 30.
  - *The higher of two decorations on a line is removed:* if it was added first, the line keeps its height, 40 in place of 20 (`_doRemoveCustomLineHeight`). In the other order upstream is right.
  - *A decoration is added to a line that has two others:* lines 4 to 6 with 20 and lines 5 and 6 with 30, line 5 gets another one with 40: upstream keeps 30 for line 5, right is 40. It depends on where the binary search meets the line (`_flushStagedDecorationChanges`).
  - *The default height changes:* the places behind a line with a height of its own stay as they were. In most files nobody sees it: the height of the lines is part of `FontInfo.equals`, so `setWrappingSettings` reports a change and the view model makes all heights anew. That was read and not tried. Above 300000 lines or 20 MB `ViewModelLinesFromModelAsIs` never reports one: 300001 lines, line 10 with 36, the default from 18 to 27: line 11 begins at 198, right is 279. Line 10 keeps its 36 in both, which is for the view model to set again.
- **The scenario `linesLayout` lets upstream compute its sums and maxima again** after a deletion, a change of the heights and a new default. That changes nothing where they were right. The last deleted line gets a height for the moment only in the first case above. Of 20000 inputs 1018 differ without any correction, and none with it.
- **A `WhitespaceId` is a number**, counted over all editors, upstream a text from a letter for the editor and a number.

## The parts of the editor (`layoutInfo` of `editorOptions.ts`)

- **`EditorLayoutInfo.compute` is `EditorLayoutInfoComputer.computeLayout`,** in a file of its own, `editor_layout_info.dart`. The minimap is computed for all sizes as in upstream; its drawing comes in stage 7.
- **The options that it reads** are `accessibilitySupport`, `folding`, `glyphMargin`, `lineDecorationsWidth`, `lineNumbers`, `lineNumbersMinChars`, `minimap`, `padding`, `scrollbar`, `scrollBeyondLastLine`, `showFoldingControls`, `wordWrap`, `wordWrapColumn`, `wordWrapIndicator`, `wordWrapOverride1` and `wordWrapOverride2`. Of `minimap` the parts `autohide`, the headers of sections and their font are open, of `scrollbar` `vertical`, `useShadows`, `horizontalHasArrows`, the sizes of the sliders, `handleMouseWheel`, `alwaysConsumeMouseWheel` and `scrollByPage`.
- **An option with several parts is a class** such as `EditorPadding`, whose constructor has the defaults. `EditorOptions.fromJson` reads it from a map: a missing part gets its default, and so does a number or a name of the wrong kind. A switch is off for `null`, 0, an empty text and `'false'`, and on for all else, as in upstream. The limits hold for an object of the class too.
- **`EditorLineNumbers` is a value with the function for the text inside,** upstream a kind and a function beside it. `EditorLineNumbers.custom` is the only one that has a function. As in upstream, a setting that is not known switches the numbers off.
- **`LineDecorationsWidth` knows whether it is in pixels or in characters.** Upstream has a negative number for a width in characters.
- **`EnvironmentalOptions.memory` is a `ComputeOptionsMemory`** that the configuration of an editor keeps. Without one each layout is computed anew, as in upstream.
- **A size without a limit counts as 0,** as in upstream. A font that was not measured has no width, so that all columns fit, as in upstream. Where there is no place for text either, one column does, upstream NaN. A height or a width below 0 counts as 0; upstream gets one when a banner is higher than the editor, and computes with it. A minimap of the size `fill` or `fit` needs the height of a line and is as with `proportional` without one.

## The layout of the view (`viewLayout.ts`)

- **`LinesLayout` keeps the last `PartialViewLinesViewportData`** until a height, a space, the padding or the number of lines changes, and gives the same object to all who ask for that place. Upstream computes it for each of them. Nobody may change its list.
- **`ViewLayout` holds the `Scrollable` itself.** Upstream has a class `EditorScrollable` between them, which only `ViewLayout` uses. The events and their order are the same, also the two in a row when another width needs a scrollbar, and so another height. The scenario `viewLayout` compares them.
- **What is measured has a fraction, places are whole.** The width of a line is given as a `double`, `Viewport` and the size of the content are whole pixels, as upstream computes them. Who asks what is at a place can give a fraction, as that of a mouse. `Viewport` is a record.
- **It also reads `scrollBeyondLastColumn` and `smoothScrolling`.** The height of the lines comes from `fontInfo`, which the option `lineHeight` of upstream returns after its computation, and whether lines wrap at the view from `layoutInfo`, of which `wrappingInfo` is a copy.
- **The columns behind the longest line can be as many as the setting allows.** Upstream cuts their width to 32 bits, so that with 1073741823 it is some other number.
- **Kept as upstream: the width of a whitespace counts from the next line that is measured on.** `changeWhitespace` only computes the height anew.
- **The time comes from a parameter,** so that a test can scroll in steps without waiting. Upstream asks `Date.now()`, the port a `Stopwatch`, which does not jump when somebody sets the clock.

## What a part of the view gets (`viewLinesViewportData.ts`, `viewContext.ts`)

- **`ViewportData` has the `PartialViewLinesViewportData` as `lines`,** upstream copies most of its members. `whitespaceViewportData` is `whitespaces`.
- **Both take the class `ViewModel`.** Upstream has the interface `IViewModel`, which only this class implements. The `IViewModel` of the port is smaller: it has what the text model and the commands of the cursors use.

## The events of the view (`viewEvents.ts`, `viewEventHandler.ts`)

- **A part of the view overrides one method, `handleEvent(event)`,** and switches over the sealed class `ViewEvent`. Upstream has a method for each of the 18 kinds. A part names the events that concern it and returns false for all others; `_` is fine there, but not in code that has to know every event.
- **All else is as upstream:** a part has to be drawn when any event of a batch says so, all events of a batch are given in their order also after one said yes, and an error in one part ends the events for this part and goes on to who sent them.
- **The class of an event is its kind.** `ViewEventType` is left out.
- **`ViewScrollChangedEvent` has the `ScrollEvent`,** upstream copies eight of its members.
