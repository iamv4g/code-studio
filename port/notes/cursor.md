# common/cursor and the options of the editor

## Options (`config/editorOptions.ts`)

- **`EditorOption<T>` is an enum whose values know their type.** `options.get(.readOnly)` is a `bool` without a cast, and an option of another type does not compile. Each value has its default, what makes a valid value of the input, and what computes the final one. Upstream has a class with an instance for each option, a number for it and a list of all, in the order of the numbers.
- **To add an option**, declare it in the enum and give the constructor of `EditorOptions` a parameter for it. `editor_options_test.dart` goes through `EditorOption.values` and fails until the option is in its list too. It checks for each one its default, that the constructor and the settings set it, and that comparing sees that one and no other.
- **A set of possible values is an enum here**, upstream texts. `EditorOptions.fromJson` reads the names that the settings use, and those are the names of the enum values.
- **How two values are compared:** with `==`. So the class of an option whose value is an object needs `==` by its content, as `EditorLayoutInfo` and `FontInfo` have it; upstream compares all the fields of any object. A list does not have that in Dart, so an option with one overrides `areEqual`.
- **How an option gets its value from others:** `compute` gets the environment and the options computed so far, in the order of the enum. So an option that reads others is declared after them; upstream relies on the order of its list in the same way. `fontInfo` comes from the environment only, and `layoutInfo` from the environment and other options; nobody can set them, and `fromJson` ignores their names.
- **`updatedWith` keeps what the update does not name**, as `updateOptions` upstream, also the other parts of an option such as `padding`, if the update comes from `EditorOptions.fromJson`. An `EditorPadding` as a value has all its parts and sets them all. To give an option its default back, which upstream does with the value `undefined`, there is `without`.
- **`layoutInfo` and the options that it reads** are in [view_model.md](view_model.md).
- **`wordSegmenterLocales` keeps a locale if `WordCharacterClassifier.createSegmenter` has something for it**, upstream if `Intl.Segmenter` does. Without the function the option is empty.
- The option has no text for a settings page and no JSON schema. They are upstream's for `package.json` of VS Code.
- **Ported so far** is what the cursor and its commands read, with `copyWithSyntaxHighlighting` for the clipboard: `autoClosing*`, `autoIndent`, `autoSurround`, `columnSelection`, `stickyTabStops`, `emptySelectionClipboard`, `multiCursor*` without `multiCursorModifier`, `overtypeOnPaste`, `readOnly`, `tabFocusMode`, `trimWhitespaceOnDelete`, `useTabStops`, `wordSegmenterLocales`, `wordSeparators`, `fontInfo` and `layoutInfo`. For the wrapping of lines there are `wordBreak`, `wordWrapBreakAfterCharacters`, `wordWrapBreakBeforeCharacters` and `wrapOnEscapedLineFeeds`; `wrappingIndent` has only its enum, because its value depends on whether a screen reader is attached. The options of the font, `roundedSelection`, `hover`, `quickSuggestions` and `unicodeHighlight` came with the configuration, see [view.md](view.md).

## Configuration (`cursorCommon.ts`)

- **`CursorConfiguration` takes the computed options**, not the whole configuration of an editor, of which it reads nothing else.
- **A change of `stickyTabStops` applies at once.** This is a deliberate difference that a user can see, and the owner agreed to it. Upstream's `shouldRecreate` does not know the option, so in VS Code 1.151.1 a change has no effect in an open editor before something else makes a new configuration. Seen there with 8 spaces and a tab size of 4: after the option was switched on, `cursorRight` from column 1 went to 2, and to 5 only after `wordSeparators` changed as well or the text was opened again. The control was `useTabStops`, which `shouldRecreate` knows: it applied at once.
- **`copyWithSyntaxHighlighting` is not part of the configuration.** Upstream has it there, but `clipboardUtils.ts` asks the view model for the option. In the installed VS Code 1.151.1, with its workbench, the field is set once and never read.
- **The height of a page counts a line of 0 pixels as one of 1.** Only the default of the option `fontInfo` has such a font; one that was measured has at least 8 pixels before the zoom. Upstream divides by 0 there, and Dart has no whole number for the result.
- **`PartialCursorState` is a sealed class.** A state has the side of the text, that of the view or both, as each member of upstream's union. Only `Cursor.setState` takes the two apart, and does nothing without both.

## Cursors

- **`CursorCollection.normalize` takes all merged cursors out at once at the end.** Upstream takes each out of two lists and changes the index of all others, so its time grows with the square of the number of cursors. Which cursor stays, its direction, and which one counts as the last added are the same; the scenario `cursors` has up to 14 selections near each other for it. Cursors that are in order and apart, as after most keys, are not sorted at all.
- **`MoveOperations` and `ColumnSelection` are objects with the configuration and the model**, which upstream passes to each of its static functions. The model is the text or the view.
- **`columnSelectRight` ends at the first line that is longer**, upstream measures all lines of the selection first. The result is the same.
- **`CursorCollection.setStates` always gets states.** Upstream also takes `null` and does nothing; whoever has none does not call it here.
- `leftPosition` and `rightPosition` are functions of `cursor_move_operations.dart`, because `transpose.ts` calls them without a configuration.

## Words, deleting and edits

- **`WordOperations`, `WordPartOperations` and `DeleteOperations` are objects** with what upstream passes to each static function: the separators or the configuration, and the model.
- **`getWordAtPosition` takes the text of the word from its line**, upstream with `getValueInRange`. That one moves a border out of the middle of a surrogate pair, which only happens next to one half of a pair. So the text of such a word can have one character more upstream; its columns are the same.
- **`executeCommands` of `command_executor.dart` is `CommandExecutor` of `cursor.ts`.** Overlapping commands are found in one pass; upstream searches all operations again for each command that loses. After an error it lets go of the selections that it tracks, upstream leaves them in the model. The scenario `cursorDelete` compares it with up to 6 cursors.
- **`cut` sorts the selections by their starts, then by their ends.** Upstream compares the start of one with the end of the other. For selections that overlap both can come first, so the order depends on how V8 sorts: Node 24, Node 26 and VS Code 1.151.1 give three different ones for the same selections, and it decides which cursor loses. Selections only overlap when `multiCursorMergeOverlapping` is off, and after it is on again until the cursors change. For all others the order is the same. So the scenarios give `cut` one selection in place of those that overlap, and a Dart test covers the order of the others.

## Indentation (`languages/autoIndent.ts`, `enterAction.ts`, `commands/`)

- **`AutoIndent` is an object** with what upstream passes to each function: the strategy and the service with the rules of the languages. `IndentConverter` is a value with the options of the text, upstream each caller builds an object of functions. One of them, `normalizeIndentation`, is only for the caller itself, `cursorTypeEditOperations.ts`; nothing in `autoIndent.ts` calls it.
- **`ProcessedIndentRulesSupport` keeps the line it was asked for last.** The search upwards asks each line about up to four rules, and upstream takes the brackets out of its strings and comments again for each.
- **`IndentationContext` makes each text when it is read.** Upstream makes all three, also when the rule needs one. Making them also makes the tokens of the lines, and with several languages in a text the result depends on that; so `getIndentForEnter` reads the text behind the range first, and `getIndentActionForType` makes the tokens of the line before it asks for the language.
- **Open question: the rules for Enter count only for the line directly below** in `getGoodIndentForLine`, as upstream. Its comment says that blank lines between do not matter, but its loop begins with the inherited line, which nearly always has text. A user meets this only when pasting with `autoIndentOnPaste`, which is off by default. Seen in the installed VS Code 1.151.1 in TypeScript, `foo();` pasted below `    case 1:`: directly below it gets 8 spaces, with a blank line between only 4. Moving a line goes past blank lines by itself and gives 8 in both cases. A change needs the owner.
- **`ColumnSelectionPasteCommand` can paste a block without any text in overtype mode over a selection:** the selection is deleted, as in insert mode. Upstream throws "Unexpected negative delta" there and changes nothing. Seen in the installed VS Code 1.151.1. An empty line between others is no such case: all lines are filled with spaces to the width of the block. A copy of a column selection always has text, so only a program can paste such a block.
- **Each text of `SurroundSelectionCommand` can be empty.** Upstream allows that only for the one behind; without a text before, it changes the text and then throws while it looks for the selection. Nobody calls it so.
- **`trimTrailingWhitespace` returns ranges**, upstream edits without a text.
- **The scenario `indentation`** compares all of this with languages that contain each other, with several cursors, and with lines whose tokens are not made yet: each function is sometimes the first that is called.
- **Left out here:** the commands of `contrib/indentation`, with their tests.

## Typing (`cursorTypeOperations.ts`, `cursorTypeEditOperations.ts`)

- **`TypeOperations` and each operation are objects** with the configuration and the model, as `DeleteOperations`. Upstream passes both to static functions, and to `typeWithInterceptors` also whether an input method is at work; here that is the parameter `isDoingComposition` of `type`.
- **The order of the operations in `type` is a rule, not a taste:** the first one with an answer types the character, and each makes the tokens that it needs. With several languages in a text another order gives another result.
- **`shiftIndent` and `unshiftIndent` of `TypeOperations` are left out.** `IndentConverter` does the same. The number of steps, which upstream lets a caller say, changes nothing there: the text is cut at its own length.
- **`TypeWithAutoClosingCommand.pair` is one value**, the ranges of the closing character and of the whole pair, or null before the command has run. Upstream has two ranges that are null on their own.
- **`PasteOperation` leaves the list of selections as it is.** Upstream sorts the list of its caller.
- **Upstream catches an error of an electric character** and types without it. Here nothing of the language runs at this place that could throw.
- **Kept as upstream, though it looks like an oversight:** a quote directly behind a backslash is typed over if the backslash is the first character of the line, and not anywhere else. This needs `autoClosingOvertype: always`, or an opening quote that was replaced by the backslash.
- **Kept as upstream:** if one cursor has a selection, a line that was copied without a selection goes above the line only for the cursors before that one.
- **The scenario `cursorTyping`** runs keys, texts that are pasted and input methods, among them Vietnamese, one after the other, with several cursors, two languages and the steps to undo and redo. Between two keys the editor sometimes has the time to make the tokens and sometimes not: a line without them gets no new indentation from a bracket.

## Commands (`browser/editorExtensions.ts`)

- **A command is a constant object with the id of upstream**, not a class with a registration. `EditorCommand<T>` knows the type of its arguments. A contribution has its commands and keys as lists, such as `WordCommands.all` and `WordCommands.keyBindings`, and nothing registers itself when a file is loaded.
- **Arguments:** code gives them typed to `execute`. What comes from the settings, from a key or from another program goes through `executeJson`. `parseArguments` returns a record around them, so that "no arguments" and "not valid" are different.
- **`isEnabled` takes the place of `precondition`** and is a question to the editor. `execute` always asks it as well. Upstream does so for a key and for `runCommand`, but `editor.trigger` goes past it: there `cancelSelection` without a selection scrolls to the cursor, here nothing happens.
- **What `execute` returns** tells whether the command ran, and why not. A command that takes longer returns a `Future`, which is in `completion` with its error. The others are done when `execute` returns, and throw at once.
- **`execute` also gets who asks for it,** `'keyboard'` if nobody says so. That is `source` of `editor.trigger` upstream, which puts it into the arguments. The events of the cursor have it, and the view scrolls differently for `'mouse'`. A `source` among arguments that are JSON is not read: who runs the command says it.
- **`EditorCommandRegistry` belongs to the application**, there is no global one. Two commands with the same id throw. Upstream lets the later one win without a word; here that needs `replace: true`, and disposing of the registration gives the earlier one back.
- **`findKeyBinding` finds the command of a key for both views:** the greatest weight first, then the greater id, as upstream, and only commands that are enabled. So Escape can belong to several commands. The view asks it only while the text has the focus, which is `textInputFocus` upstream. A key can have a condition of its own, `when`, such as the option `columnSelection` for Shift with an arrow. The other condition so far is that of a screen reader on Windows.
- **Undo, redo and select all** are `MultiCommand`s upstream: another part of the application takes them when it has the focus. Here the view decides that before it asks for the command.
- **Left out:** menus, titles and descriptions, which belong to the views, and the registration for inline edits.

## Moving and selecting (`cursorMoveCommands.ts`, `browser/coreCommands.ts`)

- **`CursorMoveCommands` is an object for one command**, with the view model that upstream passes to each static function. Most of its methods find the new state of one cursor, and the command goes through the cursors. `move` gets all of them, because some directions leave only the primary cursor.
- **`simpleMove` and `viewportMove` are one method, `move`,** which knows every direction. Upstream has the two return `null` for a direction of the other.
- **The names of `CursorMoveDirection` and `CursorMoveUnit` are those of the settings**, so there is no list of texts beside them.
- **`viewPortTop` and `viewPortBottom` stay in the text.** When only the middle of a long wrapped last line can be seen, upstream asks for a line behind the text and throws, and so it does for a negative value. Here the cursor goes to the nearest line.
- **`cursorMove` tells when it does not understand its arguments.** Upstream does nothing for a direction that it does not know, and throws for a wrong type. A unit that it does not know counts as none in both.
- **`viewPortIfOutside` takes the last line that can be seen for one that cannot**, as upstream.
- **`ICursorViewModel` has what the commands ask of the view model.** `ViewModel` implements it.
- **The scenario `cursorCommands` runs upstream's own commands**, which are loaded in Node with stand-ins for what they expect of a page, in `parity/upstream/browserStandIns.ts`. The keys in `core_commands_test.dart` are what upstream's registry has on each system.
- **The commands that type and delete are `CoreEditingCommands`.** What a key types goes from the view to the controller, not through a command.
- **`tabFocusMode` is an option of an editor, and `tabFocus` sets it for all.** The command that switches the latter is left to the application.
- **`editorScroll` takes one of three kinds of arguments:** up or down by lines, pages and the like; to the start or the end of the text; or to a side by columns. Upstream has one with a direction and a unit, and does nothing when they do not go together. As with `cursorMove`, arguments that it does not understand are told to the caller.
- **A number that is far too large scrolls to the end.** Upstream cuts it to 32 bits, so that `{"to": "down", "value": 1e300}` can go to the start.
- **A negative number scrolls the other way,** except by `editor`, where the number means nothing. So does upstream; only with `up` by `line` it goes past the start of the last line, to the last of its wrapped parts. The scenario gives upstream the rule of the port.
- **`revealLine` refuses a text without a number,** and upstream shows the first line for it. A number with a fraction loses that here, upstream then reveals only the start of the line. `"0x3"` is 0 here and 3 upstream.
- **`null` in the arguments of these two counts as missing.** Upstream refuses it.
- **Open: `type`, `replacePreviousChar`, `compositionType`, `compositionStart`, `compositionEnd`, `paste` and `cut` as commands,** which a user can give a key, such as `{"command": "type", "args": {"text": "x"}}`. Upstream has each a second time with `default:` before its name. They need an editor that types, which comes with the widget.
- **`scrollEditorBottom` goes to the last page of the view,** and so does `editorScroll` down by `editor`, with the cursor if it is asked to take it along. Upstream takes the number of lines of the text for one of the view: 100 lines that wrap into 300 stop at a third of the way, and with folded lines it scrolls past the last page. Without either both do the same. The scenario gives upstream this rule, for this command only. As upstream, it counts lines and not pixels: when the last lines have a view zone between them that is higher than the room left beside a page and a line, or are much higher than others, the last line is still below the edge. So it is in an editor that is less than two lines high.
- **The scenario `scrollCommands` has the commands that scroll,** with a real view model whose lines wrap, with folds and view zones. The smooth scrolling is only in the tests: a command that goes by lines of the text counts from where the view will be, the others from where it is.

## The controller (`cursor.ts`)

- **`CursorsController` gets a collector for the events with each call that can change something,** as upstream. Who calls it sends them when the change is complete. The view model does that.
- **The events that the cursors send are** in `view_events.dart` and `view_model_event_dispatcher.dart`, as sealed classes, and `ReadOnlyEditAttemptEvent`, which the view model sends in place of an edit. The other events are those of the view model, see [view_model.md](view_model.md). An event to scroll is one of two classes, for a place or for selections; upstream has one with two fields, of which one is null.
- **A call always says who asks for it.** Upstream lets the source be missing and takes `'keyboard'` then in some places only.
- **`restoreSelections` takes selections.** There is no `saveState`: the selections of the editor are the state. Upstream stores each with a flag that it does not read.
- **`cursorColumnSelectData` is a property.** After every other change of the cursors it stands for the primary cursor, as upstream.
- **The closing characters that the editor has typed** are decorations, and are compared with the sorted selections in one pass.
- **`executeEdits` inside of another edit leaves that one as it is.** A listener of the text can call it while the keyboard types. Upstream then takes the outer edit for finished: the cursors follow the text during the rest of it, which goes wrong with one error that is reported. The text, the cursors, the events and the reasons are the same.
- **`executeEdits` finds the pair in a suggestion or a snippet** by the last closing character in its text, as upstream, also if that belongs to another pair in the text.
- **The scenario `cursorController` runs whole steps of a user** next to upstream: keys, input methods, pasting, commands, undo, changes from outside, options, another wrapping and injected text. It compares every event. It leaves out a block without any text, see "Indentation".
- **Redo never brings back the cursor of a command that lost.** Upstream takes these cursors out of the list after the history has it, so a listener of the text that calls undo during the edit keeps them there. The scenario `cursorController` only calls undo there with one cursor.
