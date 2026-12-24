# common/cursor and the options of the editor

## Options (`config/editorOptions.ts`)

- **`EditorOption<T>` is an enum whose values know their type.** `options.get(.readOnly)` is a `bool` without a cast, and an option of another type does not compile. Each value has its default, what makes a valid value of the input, and what computes the final one. Upstream has a class with an instance for each option, a number for it and a list of all, in the order of the numbers.
- **To add an option**, declare it in the enum and give the constructor of `EditorOptions` a parameter for it. `editor_options_test.dart` goes through `EditorOption.values` and fails until the option is in its list too. It checks for each one its default, that the constructor and the settings set it, and that comparing sees that one and no other.
- **A set of possible values is an enum here**, upstream texts. `EditorOptions.fromJson` reads the names that the settings use, and those are the names of the enum values.
- **How two values are compared:** with `==`. So the class of an option whose value is an object needs `==` by its content, as `EditorLayoutInfo` and `FontInfo` have it; upstream compares all the fields of any object. A list does not have that in Dart, so an option with one overrides `areEqual`.
- **How an option gets its value from others:** `compute` gets the environment and the options computed so far, in the order of the enum. So an option that reads others is declared after them; upstream relies on the order of its list in the same way. `fontInfo` and `layoutInfo` come from the environment only; nobody can set them, and `fromJson` ignores their names.
- **`updatedWith` keeps what the update does not name**, as `updateOptions` upstream. To give an option its default back, which upstream does with the value `undefined`, there is `without`.
- **`layoutInfo` has only the width and the height of the editor.** The place of its parts comes with the view, and the options that decide about it.
- **`wordSegmenterLocales` keeps a locale if `WordCharacterClassifier.createSegmenter` has something for it**, upstream if `Intl.Segmenter` does. Without the function the option is empty.
- The option has no text for a settings page and no JSON schema. They are upstream's for `package.json` of VS Code.
- **Ported so far** is what the cursor and its commands read, with `copyWithSyntaxHighlighting` for the clipboard: `autoClosing*`, `autoIndent`, `autoSurround`, `stickyTabStops`, `emptySelectionClipboard`, `multiCursor*` without `multiCursorModifier`, `overtypeOnPaste`, `readOnly`, `trimWhitespaceOnDelete`, `useTabStops`, `wordSegmenterLocales`, `wordSeparators`, `fontInfo` and `layoutInfo`.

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
