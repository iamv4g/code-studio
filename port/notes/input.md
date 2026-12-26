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

## The comparison with VS Code

`parity/bin/view.dart` has inputs with keys, `parity/lib/key_inputs.dart`. The browser presses them as a keyboard does, over its interface for tools; the test of `fonaco` sends the same ones as Flutter's engine does. After each step the text, the selections and all that is compared for the view have to be the same. A picture is drawn after each key.

Faults that were put in on purpose, with the inputs that noticed them, of 92 with 30 that have keys: Shift is lost 30, Alt is lost 24, Cmd and Ctrl are swapped 29, Page Up is taken for Page Down 12, Escape is not known 9, letters are moved by one 27.

Left out are the keys that only scroll, whose commands are not ported yet, and Shift with Delete, which cuts. The machine that compares decides on the system: CI has the keys of Linux, a Mac those of macOS. Those of Windows, AltGr and the number pad are only in the tests of `key_press.dart`.
