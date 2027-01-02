# contrib/snippet

A snippet is text from outside: from a user, an extension or a language server. Nothing in it may hang the editor or throw.

## What a snippet is read as (`snippetParser.ts`)

- **`Marker` is sealed**, and only `Placeholder`, `Variable` and `TextmateSnippet` have children. A `Choice` has its texts as strings. `Transform` and `FormatString` are no markers, because they never lie in the text: a transform is a constant with its parts, in `snippet_transform.dart`. `text` is what `toString` is upstream.
- **What is deeper than 100 placeholders is text.** Upstream goes one call deeper for each and ends with an error at some thousands.
- **Placeholders with the same number take over at most 100,000 parts and 16 million characters from each other.** `${1:$2$2}${2:$3$3}` and so on doubles with each one: upstream takes all memory with a snippet of 300 characters. What is beyond the limit stays empty, and can still be typed in.
- **With five tokens read for each that is there, `/` begins no transform anymore.** A snippet that begins thousands of transforms without an end was read from each of them to the end. Without a `}` behind it, or with more than seven flags, a transform is left at once: no result hangs on the rest.
- **A number above 2^53 - 1 is that number.** Upstream rounds it, and some become the same.
- **A fragment (`parseFragment`) is not joined with the text before it.** Upstream joins them, and then does not find its first text among what was added, so that its second line is not indented.
- **`toTextmateString` keeps all flags of a transform**, and writes `\` before what would end it. Upstream writes only `i` and `g`. As upstream it joins a placeholder with a digit behind it: `${1}2` becomes `$12`.

## Transforms

- **An expression ends before a user has to wait.** A `RegExp` cannot be stopped. So `BoundedExpression` finds the match itself, with its groups, one step after another, and gives up when there are too many. A `RegExp` is asked only for a single character or place. All transforms of one action have 2 million steps together, and up to 8 million more for long texts, 8 for each character; what they write is at most 16 million characters. What is written costs steps too, 4 for each character whose case changes. Beyond that a text stays as it is. An expression that takes for ever ends after 30 ms. The worst that we know takes 0.2 s, and 0.8 s on the web, with a text of 1 MB.
- The budget of the find box is not enough here: it looks at the expression alone and takes the worst text, and would refuse `^(\s*)(.*)$` for a selection of 50 lines.
- It is slower than a `RegExp` where that does not go back, but not so that a user notices: a transform of a file name takes 1 µs, one of 20,000 lines with `^(\s*)(.*)$` 23 ms, on an M1 Pro.
- `BoundedExpression` knows all that Dart's `RegExp` does, also flags for a part, `(?i:a)`. Its test compares the match and the groups of 4000 random expressions. One difference is left: with `u` Dart's engine also finds places between the two halves of a character, with `\B` or a negative look such as `(?<!^)`; here there is none. Something new that it does not know leaves the text as it is.
- **`kebabcase` loses no letter.** VS Code makes `5-parser` of `HTML5Parser` and `foo-x` of `foo.BAR.x`, and leaves out letters without case beside others. Where it loses none the result is that of VS Code, with the signs that it keeps: `c#`, `c++`, `readme.`.
- **A transform of a mirrored placeholder keeps its flags.** Upstream's copy has only `i` and `g`, so that `m`, `s` and `u` are gone at the second place. With `y` each text is searched from its beginning; upstream goes on where the last one ended.
- **`v` is taken for `u`,** because Dart has no `v`.
- Case does not depend on the language of the system: `i` becomes `I` in Turkish too.

## Variables (`snippetVariables.ts`)

- **What the system and the application know is in `SnippetEnvironment`**: the time, the time zone, the folder that is open, how a user reads a path, random numbers. It stands for `ILabelService` and `IWorkspaceContextService`. An application extends it and hands it to `EditorServices`. Without that the variables of the folder have no text, paths are those of the system, and `CURRENT_TIMEZONE_NAME` is a short name such as `CET`, because Dart does not know `Europe/Paris`.
- **All cursors get the same time, and the clipboard is cut into lines once.** Upstream makes each resolver anew for each cursor.
- **The lines of a selection stand as deep as the line of the variable.** VS Code takes the white space of the last text before the variable, also in the middle of a line: after `\t// $1 $SELECTION` it puts one space before the second line, and not the tab. At the first line of a snippet it looks at how deep the text stands already, although the lines of the selection have that themselves.
- **Random texts always have six signs.** Upstream takes the last six of a number, which can be fewer or `1e-7`.
- A selection over which the user has typed comes from a function, until contrib/suggest has `OvertypingCapturer`.

## A snippet in the text (`snippetSession.ts`)

What a user gets in valid use is as in VS Code, apart from the cases below, in which VS Code loses or spoils something. `parity/upstream/snippetSession.ts` corrects them there and compares the rest.

- **A template is read once for all cursors**, and its white space is adjusted once for all lines that stand equally deep. The decorations of all cursors are made in one change, and the transforms of all cursors are one edit: a listener hears of it once, and one undo takes it back.
- **A transform gives depth only to lines that it brings itself.** VS Code gives it to the lines of the value too, each time that the user goes on or back, so that they move to the right with every press of Tab: 4 columns deeper each time in a line that begins with 4. In a snippet inside of another one, and in one of several edits, the depth is that of its own line.
- **A transform that changes nothing makes no edit.** In VS Code the edit takes away the places inside of a mirror. If two lie in each other, the outer one counts, also if both begin at the same place, and if two meet in the middle of an emoji, as after an undo, the first one; VS Code throws. A place that is left out because the user has removed it is not transformed, and neither is one that has just come with a snippet inside of another one.
- **Texts get the line ending of the file before the places are counted.** A text buffer changes them anyway. With lines of Windows in the clipboard and `\n` in the file, everything after `$CLIPBOARD` stands too far on in VS Code, by one for each line.
- **The places of a snippet inside of another one come in its own order.** VS Code works with fractions, which mix them up from ten places on. Those inside of the last place stay last. In `${2:x ${1:a}}$0` the user is at the second place, and a snippet `${1:b} ${2:c}$0` comes there, in place of the first one: here they go to `b` and then to `c`, upstream leaves out `b`.
- **What comes from several edits**: a placeholder can have its text from a later edit. In VS Code the earlier one stays empty, the places after it are wrong, and a part of the file comes twice: `aaa bbb` with `<$1>` before it and `[${1:name}]` behind it becomes `<>aaa bbb bbb[name]`. Each place is counted from its own edit, so that the text between them is not copied. If the editor removes the white space of a line there that it had indented itself, all places after it are wrong in upstream. Lines inside of a placeholder stand as deep as the others. Where one edit takes the indentation of a line away and the next one begins right behind it, the indentation stays away; upstream puts it before the second edit again. Edits that overlap are not made; VS Code throws.
- **Cursors so close that one would take what is at the other** share it: the later one begins where the earlier one ends. VS Code throws.
- **Selections that touch can come in any order.** With `abcdef`, `de` selected first and `abc` second, `${1:$TM_SELECTED_TEXT}-$0` and a letter give `Z-Z-f`. Upstream pairs the edits with the cursors by their order, takes the wrong places and makes `Zc-Zf`. The same holds for a snippet inside of another one after a `cut`, which puts the cursors into another order. Where an undo has put several places at one, the order of the snippets in the text counts.
- **Places that are not at every cursor**, because a variable has a text at one of them and its default at another, end the session. VS Code throws.
- **Whether the cursors are still in the placeholders** is asked after each move. It looks at the active ones first, and at the number of the others before it asks for their places.

## The commands (`snippetController2.ts`)

- **`SnippetController` is the `EditorContribution`**, with `insert` and `apply` for those who bring a snippet, and `SnippetCommands` for the keys: Tab, Shift+Tab and Escape. What upstream keeps in context keys it says itself: `isInSnippet`, `choice`, `hasNextTabstop` and `hasPreviousTabstop`. It listens to the editor only while there is a snippet.
- **A choice has its first option in the text, selected, and the user types over it.** The list of the options comes with contrib/suggest. `SnippetController.choice` tells it which options there are, `choiceRange` where they go, and it calls `next` when the user has taken one. The binding of Shift+Tab that comes before the list is there already.
- **An undo that takes the snippet away ends it.** VS Code goes on in it: after `$1 ab` is inserted and undone, Tab still jumps and does not indent. There nobody hears of the undo when the cursors stay where they are, and when they move, the text does not know yet which version it is. **A redo that brings the snippet back goes on in it**, from its first placeholder. VS Code never left it, but its places have shrunk to nothing with the undo: after `${1:a} b ${2:c} d`, an undo and a redo, Tab goes past the `c` to the end. Here the places are made again from where the edits had put the text, when the text has the same version again. Until then the snippet rests: it has no decorations and no key but Escape, and the next edit, another text, another snippet or Escape drops it. An undo inside of a snippet, of typing or of an inner snippet, is as in VS Code: nothing is made again there.
- **On the way to the next placeholder nobody asks whether the cursors are still inside.** A transform moves them, and upstream can end the snippet then, before they are where they belong.
- **A snippet that cannot be inserted**, in an editor that is read-only or with edits that overlap, leaves nothing behind. Upstream writes an error into the log for the second case.
- **Who listens can end the snippet, begin another one, show another text or dispose of the editor** at any moment: while the first one comes, while it ends, and when they hear that the user is in it. The last one counts. `snippet_controller_listeners_test.dart` does it at random.

Tried in VS Code itself, each with a control: `kebabcase`, the flags of a transform, the lines of a selection, the depth of a transform, twelve places inside of another snippet, the text in a later edit, and the undo. All other differences on this page were seen in upstream's own code, which the comparison runs.
