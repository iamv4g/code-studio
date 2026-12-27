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

## The comparison with VS Code

`parity/bin/view.dart` has inputs with keys, `parity/lib/key_inputs.dart`. The browser presses them as a keyboard does, over its interface for tools; the test of `fonaco` sends the same ones as Flutter's engine does. Texts are typed in between, a letter with its key and others as an input method gives them. After each step the text, the selections and all that is compared for the view have to be the same. A picture is drawn after each key.

Faults that were put in on purpose, with the inputs that noticed them, of 92 with 30 that have keys: Shift is lost 30, Alt is lost 24, Cmd and Ctrl are swapped 29, Page Up is taken for Page Down 12, Escape is not known 9, letters are moved by one 27.

Left out is Shift with Delete, which cuts. The machine that compares decides on the system: CI has the keys of Linux, a Mac those of macOS. Those of Windows, AltGr and the number pad are only in the tests of `key_press.dart`.
