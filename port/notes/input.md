# The keyboard and the input of text

What `fonaco` does with a key and with a typed text: `src/vs/editor/browser/controller/editContext`, with the keys of `src/vs/base/browser/keyboardEvent.ts`. The code is in `controller/edit_context`.

## Keys (`key_press.dart`, `editor_input.dart`)

- **`EditorInput` goes around the widget that shows the editor.** It has the focus and tells the view model of it. Upstream's `FocusTracker` watches an element of the page and does not trust its events; Flutter has one place that knows the focus. It also stops watching while the input method is off, for a chord of two keys, and moves the focus to a hidden element; that has no counterpart, as here only the connection to the system would close. When a widget inside of the editor has it, or the window loses it, the text does not have it.
- **The focus is told when Flutter has built all widgets,** also when a widget goes or shows another editor. A widget that listens may change then. Who disposes of the editor before its widget hears nothing.
- **The system gets what the editor leaves.** On macOS and Linux the engine asks Flutter first and gives a key that nobody handled to the input method. On Windows the input method comes first, and Flutter never hears of a key that it takes. So the editor says one of three things: it has run a command; the key is for the system alone; or the application may look at it.
- **A key that types is for the system alone.** The shortcuts of an application do not see it, because those of `WidgetsApp` press a button with a space or with Enter. The application can take a key before the editor with `onKeyEvent`, which is `onKeyDown` and `onKeyUp` of upstream, and give any key a command of its own.
- **Alt with a letter opens a menu on Windows and Linux.** The engines name a character for it, but the system types none, so the application gets the key.
- **A key without a command and without a text goes to the application,** such as Escape when nothing is selected, Tab in an editor that is read-only, or F5.
- **A letter is the key that types it in the layout of the user,** as in Chrome. The engines for macOS and Linux name the Latin letter of the American keyboard where a layout has none, and Windows has such a name for each key. In a browser the place of the key counts then.
- **Keys with other signs are not in `KeyCode` yet.** Where `/` or `]` is depends on the layout, and only commands of contributions use them.
- **AltGr on Windows** comes as Ctrl with Alt. If it types a character, it is no command.
- **The number pad** has the same names for its keys whether it types or moves. It moves when the key types nothing. On Windows it has no commands with Ctrl or Alt: the engine names no character then, and Flutter tells only the changes of Num Lock since the start, and to take Ctrl with the decimal point for Ctrl with Delete would delete a word. VS Code moves there when Num Lock is off.
- **While a widget inside of the editor has the focus,** such as the field of a search, the text of the editor does not have it: nothing is typed, no cursor moves, and a composition ends. Only the bindings with `whileInWidget` hold then. Those are the bindings of upstream that ask for `editorFocus`, in the binding or in the command, for the widget itself, such as `hoverFocused`, or for no focus at all. Select All, Undo and Redo are the exception: they ask for no focus upstream because they work in any field that has it. A field of Flutter has its own keys for them, so they do not get the flag here. The `onKeyEvent` of the application hears only the keys of the text, as `onKeyDown` of upstream.
  - Flutter hears the keys of a field for text (arrows, Backspace, Ctrl+Z) near the root of the application, behind the editor. So a key with such a binding never reaches the field, as in a page. A key that a field uses, such as Enter, needs a condition for that, in the command or in `when`; F8 needs none, and has none upstream.
  - While the field composes a text, its keys are for the input method, as in the text of the editor. That holds for the fields of Flutter, which tell what they compose. Another widget with an input of its own has to take these keys itself.
  - `ViewModel.hasFocus` is that of the text, and `hasWidgetFocus` that of the text or a widget. The cursor and `renderLineHighlightOnlyWhenFocus` follow the first one, as upstream. One listener at the `FocusManager` serves all editors, as the node of an editor is not told when a widget inside goes with the focus, and it looks again when an editor is built.
  - **An editor that loses the focus tells it before another one tells that it has it,** in the order: text lost, widget lost, widget got, text got. So an application can keep the editor that has the focus. That holds for what the view models tell; the listeners of a `FocusNode`, such as that of a field, are called before.
  - One limit: when the focus moves in or out without a change, with a `GlobalKey` or with a `FocusNode` of the application, and the editor is not built then, it hears of it at the next change.
- **The option `tabIndex`** has no counterpart. Flutter has its own order of the focus, and the application gives the editor a `FocusNode`.
- **A text that comes with the key of a command is typed.** Some programs type for the user, such as input methods for Vietnamese, and send a text with any key.
- **A command that fails is reported, and its key counts as used.** Otherwise the system would type it.

## Typing (`edit_context.dart`, `system_text_input.dart`)

The letters come through the text input of the system, and with them what an input method makes of them, a text that is dictated, and an accent that is chosen after holding a key. Flutter gives them as changes to a text that the editor has told the system before.

- **What a change means is in `donaco`,** as `EditContext`, which needs no Flutter. `SystemTextInput` in `fonaco` is the connection.
- **The system gets a piece of the text,** the line of the first cursor or all lines of its selection, as from upstream. **Of a long line it is only what is near,** at most 2048 characters on each side, and of a long selection only its two ends. Upstream sends all of it: after Select All that is the whole file, at each change. The piece stays where it was in the line while the cursor stays well inside of it, so that a letter in the middle of a long line sends nothing.
- **A letter sends nothing back.** The system has the text already, as it has made the change itself. It gets a state only when the editor did something else: a second bracket, an indented line, a command, or nothing in a read-only editor.
- **After a command the system gets the state in the same turn,** before the next key. Some programs for Vietnamese send Backspace, which is a command here, and then the new letters, without a pause. Changes by a program are told once, when all of them are made.
- **A change that comes late hits no other place.** The system can change a text that a program or a command has changed meanwhile. What was typed then is typed where the cursor is now. A replacement of other characters does nothing, because they are not there any more, and the system gets the text as it is. Upstream takes the numbers as they are. A change can be late for one second after the system got another state. One letter can be lost: Flutter tells of an "a" over a selected "a" only that the cursor moves, and when that comes late it is taken for no more.
- **A change that only deletes what is selected does nothing,** as in upstream, and the system gets the text again. A key that deletes is a command and does not come this way.
- **What Flutter leaves out of a change is put back.** When the typed text begins with what was selected, Flutter tells only the rest, and nothing at all when both are the same. The editor needs the whole text: for the other cursors, and to indent after Enter.
- **What the engine for Linux tells wrongly is put right, where it can be known.** When an input method deletes characters around the cursor, it tells the whole new text as if it were typed at the begin. It does the same, in the place of the selection, when it moves the cursor itself, for Home or End that no command took; that does nothing here, as in upstream. When a change can mean several things, the newest state that the system had and that explains it as typing counts. Several characters that are there already are not taken for typing, a single one is. So these cases stay wrong:
  - With the cursor at the begin, a "/" before the line "/" is typing. So End with other keys, for which there is no command, writes that character once more.
  - An "a" that can have been typed late at the begin is that, and no deletion of all that follows it. So an input method that deletes the end of a line but for its first character writes that one instead, if the cursor was at the begin less than a second before.
  - A text of several characters that is dictated or chosen before a line that has only the same text is lost, and so is one over a whole line that is the same, or over its first part when the line comes out the same.
  - Such a text that comes late, when the line begins with it and the cursor has moved to the right within that second, is taken for the deletion of all that follows it. Undo brings that back.
  - The other way round, a deletion that comes late and leaves one character is taken for that character when the cursor had been at the begin, and a late End for typing when a newer selection explains it so.
  - A late move to the begin deletes the character of a line that has only that one.

  Known from its sources, not tried on Linux.
- **A replacement away from the cursor leaves what is between,** as in upstream, and the cursor goes where the system has it. Upstream counts from the end of what it replaces.
- **No help with writing:** no corrections, no suggestions, no other quotes or dashes, as in upstream. macOS makes a full stop of two spaces behind a word, unless the user has turned that off, and Flutter has no option against it. Here it stays two spaces, as two spaces in code are often meant to line something up. A full stop with a space that is dictated in the place of the space right before the cursor looks the same, and becomes a space too. The space is typed then, and the system gets the text as it is. What the editor of VS Code does then was not tried.
- **Telex of macOS composes nothing.** A letter that changes the word replaces the word before the cursor, or what was typed of it since the cursor came there or Backspace was pressed. This is known from a recording of what Flutter's engine tells, and the tests type the words of that recording. Such a replacement is typing for the editor: nothing goes back to the system, undo takes the whole word, and each cursor gets it.
- **Enter is a text,** `\n`, on all systems. The action that comes with it is not used.
- **Two halves of a character that come one after the other** are joined by upstream, for a browser that sends them so. The engines of Flutter send them together.

## Composition (`edit_context.dart`, `system_text_input.dart`)

An input method shows a text while it is still open what it will be: Latin letters that become Chinese characters, a syllable of Korean, or an accent that waits for its letter. It is in the model from the first letter, as in upstream.

- **Nothing goes to the system meanwhile.** A new state would end the input method, or give it a text that it did not make. Its changes count from the cursor, so that the text around it can change: a program, or the same letters at the other cursors. Upstream counts from the begin of the line, and with a second cursor in front of the first one in that line it changes letters that nobody has touched.
- **What is composed is marked in the model.** The mark moves with the text, and it shows whether the text is still there. When it is another one, or the cursor goes away from it, by a click or a command of a program, the composition ends and what is there stays. Upstream goes on, and the next letter comes to where the cursor is then.
- **To end it takes a new connection to the system.** The engines for macOS and Windows stop the input method when the client goes. The one for Linux only stops it when the input is hidden, and Flutter hides it only if there is no connection for a moment.
- **While it goes on, each key is for the input method,** as in upstream, also one with Ctrl. On Windows Flutter only hears of keys that the input method did not want, so that they are run as usual.
- **On macOS a key with Cmd runs its command at once,** and what is composed stays if the command ends it. The applications of macOS get such a key before the input method does. One for Chinese or Japanese keeps a phrase open until the user chooses, and undo or paste would do nothing until then. What the editor of VS Code does then was not tried. To try it with a real input method: type `nihao` in Pinyin and, before choosing, press Cmd+Z, Cmd+V or Cmd+Right. Each has to do at once what it does otherwise, and the next letter begins a new text. The Telex of macOS composes nothing, so that the rule does not matter for it.
- **A key that the input method does not want runs its command after all.** In a browser it comes back by itself. The engine for macOS names a command of macOS for it, and the editor takes its own one for the key. The engine for Linux says nothing, so that only the keys that move the cursor are known: when one of them ends the composition, it was not for the list of the input method. Others, such as Ctrl+Z, do nothing then on Linux, and have to be pressed again.
- **An underline shows the text, a thick one the part that is chosen.** Upstream has a border at the bottom, and a frame in the themes with high contrast. The lines have the color of `editor.compositionBorder`.
- **When it ends, the system hears of it only after all that belongs to the key.** A letter in Korean ends one syllable and begins the next one, in two messages. A new state in between, for a second cursor in the line or a bracket that is closed, would end that one too. So the editor waits for the next turn, and so does a key on Linux that has ended the composition: with some input methods the text comes last.
- **The engine for Linux tells the cursor once more when a composition ends,** as it was before the key. Outside of a composition a move of the cursor from this engine does nothing, unless it is a letter that is typed over the same letter, or all of the text is deleted.
- **The list of the input method stands at the begin of the composed text,** or of its last line when it is wrapped, so that it does not move with each letter. Its place is told after a picture, and only when it is another one. The engine for Linux adds the width of the text to it, and so gets none.
- **What the engines leave out is put back.** While a part of the text is chosen, the engine for macOS names only that part, though all of it is new. Those for Windows and Linux do not tell that the first letter takes the place of a selection.
- **A text over a selection has the cursor behind it,** also when the input method has it elsewhere, as in upstream.
- **The recordings of upstream** in `textAreaInput.test.ts` are tests of `EditContext`, all 19. They were made in browsers, for the hidden text area, which is not ported. What the input methods do is the same. The events of the browser between that have no counterpart.

All about the engines is known from their sources. On macOS the dead key for an accent, Option+E, was recorded and does what they say. It was not tried with input methods on Windows and Linux.

### A second cursor in front of the first one

Upstream tells the input method the line once, before it begins, and takes the places in its answers as places in that line. The first letter is typed at both cursors. When the other cursor stands in front of the first one in its line, all behind it has moved by one letter then, and upstream replaces the characters beside the composed text. It goes on so with each letter.

To try it: write `one two`, click at the end of the line, add a cursor at its begin with Alt, and compose `tiên`. The Telex of macOS does not compose; here the tests show that its words come out right at such cursors, and upstream was not tried with it. After each composed text the line is

| Composed | Upstream | Here |
|---|---|---|
| `t` | `tone twot` | `tone twot` |
| `ti` | `tiione twtii` | `tione twoti` |
| `tie` | `tieetione tieeti` | `tieone twotie` |
| `tiê` | `tiêtieetiotiêtieeti` | `tiêone twotiê` |
| `tiên` | `tiêtieetiênntiêtieet` | `tiênone twotiên` |

With the cursors added the other way round, the first one at the begin, both have the right column. The left one is what the editor of VS Code did in Chrome, with the texts sent over its interface for tools. It was not tried in VS Code itself, nor with a real input method.

## Copy, cut and paste (`clipboard_utils.dart`, `system_clipboard.dart`)

Ctrl or Cmd with C, X and V, and Ctrl+Insert, Shift+Delete and Shift+Insert but on macOS. In a page the browser does it and tells the editor; here the editor hears of the key itself. A command that has one of these keys comes first.

- **The clipboard of the system has only the text.** Flutter gives no more. What VS Code writes beside it, that it is a whole line, a block or the texts of several cursors, `PlainTextClipboard` keeps for the last text that was copied, and it counts as long as the clipboard has the same text. Upstream does that too where a browser takes no format of its own. So all editors of the application know it, and VS Code beside it does not.
- **An application can give an editor another clipboard.** `EditorInput` takes an `IEditorClipboard`, which can write `ClipboardMetadata.toJson` under the name that VS Code uses, and read files.
- **Colors are not copied.** The text with its colors as HTML waits for `getRichTextToCopy` of the view model, and a clipboard that takes it.
- **Nothing to copy leaves the clipboard as it is,** when all selections are empty and `emptySelectionClipboard` is off. In a page the browser empties the clipboard then. The command of VS Code leaves it too, and already when the first selection is empty; here the others are copied and cut then, as in a page. A cut of nothing ends the step for undo, also as in a page.
- **A cut deletes at once,** and does not wait for the clipboard, so that the next key finds it done.
- **A paste waits for the clipboard.** A page has the text at once, Flutter asks the system for it. A letter that is typed before the answer comes stands in front of what is pasted. On Linux another program may have to give the text. How long that takes was not measured. To let all later input wait for the text was tried and given up: the system goes on while the editor waits, and each kind of input needs a rule of its own for that. A command inside of a composed word lost a letter or brought a cut word back, a key whose command did not apply was swallowed, and so were letters when the application built the editor anew. A letter in the wrong place is less bad than one that is gone.
- **What is pasted goes to the editor that had the key,** if it still shows the same text when the clipboard answers.
- **The language of a copied text is not told yet.** Upstream knows it from the text with its colors, for a single selection. What VS Code has written of it is read by a clipboard of the application that takes its format; the one of the system has only text.
- **There is no `id` of a copied text.** Upstream only writes it into its log.
- **The events before copy, cut and paste** (`onWillCopy`, `onWillCut` and `onWillPaste`), with which a contribution takes over, come with the first one that uses them, `contrib/clipboard` or `contrib/dropOrPasteInto`.

## The comparison with VS Code

`parity/bin/view.dart` has inputs with keys, `parity/lib/key_inputs.dart`. The browser presses them as a keyboard does, over its interface for tools; the test of `fonaco` sends the same ones as Flutter's engine does. Texts are typed in between, a letter with its key and others as an input method gives them. Words are composed, and compared before their end too, with the cursor behind the text, in it, or with a part of it chosen. When another cursor is in front of the first one in its line, all is left out from there on, because upstream does it wrong, and the number of these steps is told. After each step the text, the selections and all that is compared for the view have to be the same. A picture is drawn after each key.

Faults that were put in on purpose, with the inputs that noticed them, of 92 with 30 that have keys: Shift is lost 30, Alt is lost 24, Cmd and Ctrl are swapped 29, Page Up is taken for Page Down 12, Escape is not known 9, letters are moved by one 27.

Left out is Shift with Delete, which cuts as Ctrl+X does. Copy, cut and paste are events that the page sends to itself, with data of its own: the clipboard of the machine is not touched. After each step what is copied has to be the same, and whether it is a line, a block or the texts of several cursors. A text from another program can be the one that was copied last, which both then take for their own. The machine that compares decides on the system: CI has the keys of Linux, a Mac those of macOS. Those of Windows, AltGr and the number pad are only in the tests of `key_press.dart`.
