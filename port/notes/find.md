# contrib/find

What the find box does in the text of an editor. Each fault of VS Code below was tried in the installed 1.151.1 on 2026-12-31, with the control that stands beside it.

## What takes the place of a match (`replacePattern.ts`, `replaceAllCommand.ts`)

- **`ReplacePattern` has a list of sealed pieces**, a fixed text or a group with what `\u`, `\U`, `\l` and `\L` before it do to its letters. Upstream has two states and a piece whose fields are null in turn.
- **The signs for the case work on whole letters.** `\u$1` makes `𐐀x` of `𐐨x`; VS Code leaves it as it is, and makes `Foo` of `foo`. `\L$1` and `\l` give the sigma its form for the end of a word, as Transform to Lowercase does in both editors; VS Code changes one unit after another and writes `οδοσ` for `ΟΔΟΣ`. An emoji counts as one letter for `\u`, not as two. The same holds for "Preserve Case".
- **A `$` that begins nothing leaves the sign after it alone.** `x$\ny` puts a line break behind the `$`. VS Code takes the `\` together with the `$` and writes `x$\ny` as it stands, while `x\ny` gives the line break.
- **`ReplaceAllCommand` sorts only what is out of order**, and joins ranges that touch each other in one pass.

## What is searched for, and the marks (`findState.ts`, `findDecorations.ts`)

- **An event has a set of the parts that changed**, upstream 13 fields. `isSearching` and `filters` are left out: only the find box of the notebooks reads them.
- **An option that counts in place of the user's is a `bool?`**, and null is upstream's `NotSet`.
- **`searchScope` is empty for "everywhere"**, upstream null. **Each new scope counts as a change.** Upstream compares the ranges in a wrong way: a scope without a range of the old one is no change, and the same one again is one. In VS Code: lines 1 and 2 are selected and searched with "Find in Selection", then lines 3 and 4 with the same command, and Replace All still changes lines 1 and 2.
- **The marks are looked through by halves.** The matches of one search are in the order of the text and never cover each other, and no mark grows, so they stay in that order after an edit. Upstream goes through all of them for the next one, the one before, and the number of the one at the cursor.
- **The number of a match is that of the match that is selected.** Upstream takes the first mark that touches the selection, so with `aaa` and a search for `a` it says 1 for the second one after the search has run again.
- **With more than 1000 matches the one that the cursor has left looks like the others again.** Upstream gives it back the look with a mark of its own at the scrollbar.

## The search (`findModel.ts`)

The scenario `findModel` runs upstream's model and ours on the same texts and steps. Where this section says that upstream is wrong, `parity/upstream/findModel.ts` corrects it there, with another method than the port.

- **Replace All has one meaning.** From 19,999 matches on upstream takes another way, one `String.replace` over the whole text. In VS Code, with 19,998 matches as the control and 20,000 as the case: "Match Whole Word" is ignored and `ab` becomes `xb`; `$&b` in a plain replacement puts the match in, where the control writes `$&b`; `x$2` with one group writes the place of each match, `x2x4x6`, where the control writes `x$2`. There is one way here for any number.
- **19,999 matches are marked and counted, as upstream.** A move past the last mark, and each replacement, looks in the text itself. With several scopes these are the first 19,999 of all; upstream marks as many in each.
- **The match before the cursor, for an expression over line breaks and behind the marks,** is looked for behind the last mark. Upstream takes the last one of the first 9,990 of the text: in VS Code, with 21,000 lines and `a\n`, Find Previous from line 20,500 goes to line 9,990, and from line 9,000 to line 8,999 as it should.
- **A move or a replacement right after an edit searches first.** The marks are made anew 100 ms after the last edit. VS Code goes to a mark in the meantime although its text does not match any more: in `ab ab ab`, when the second is made `xb` and Find Next follows at once, it selects `xb`; 400 ms later it goes on to the third.
- **After a replacement the search goes on behind the new text.** Upstream adds the length of the replacement to the column. With a line break in it that is a place on the first line, before the new text, and the new `a` of `\na` is selected in place of the next match.
- **"Find in Selection" within a line can replace what it marks.** The ends of the selection are the ends of the text that is searched, so `^foo` in the selected `foo` of `xfoo` is marked in both, and `^.*$` finds just what is selected. VS Code looks for the match anew in the whole line to replace it, finds nothing there, and does nothing; with a selection from the start of the line it replaces it. Here the search stays in the scope. That `^` were the start of the line only was considered and left: it would change what VS Code finds, and `$` at the end of a selection has no such meaning in an expression like `.*$`.
- **A replacement is made in each of several scopes.** VS Code only looks into the first one for the match to replace: with lines 1 and 3 as scopes and the match on line 3 selected, Replace goes to line 1; with one scope over all three lines it replaces it.
- **A scope of whole lines is cut only when it is set.** Upstream takes the last line away with each new search if it is empty, for it looks as if the user had selected up to its start. With `a`, an empty line and `b`, `a|^$` and the first two lines as the scope, VS Code does not replace the second match any more after the first.
- **Scopes that share some text are one**, for a match in both would be there twice, and out of order. This also holds for whole lines: of two selections that end and begin on the same line, both take all of it.
- **A whole word is looked for with its line around it.** For Replace upstream searches the text from the cursor on, so with the cursor behind the `x` of `xab ab` it takes the first `ab` for a word, selects it, and the second Replace makes `xX ab`; with the cursor before the `x` it makes `xab X`.
- **Replace in a text that is read-only** goes on to the next match, as upstream does for most replacements. With an empty one, or one that begins with the match, upstream stays where it is.
- **Find Previous behind the last mark** looks backwards line by line. An expression over line breaks has to be followed from the last mark on, which took 150 ms for the last match of 300,000 lines on the VM; upstream needs 6 ms, but finds another match.
- **In a text of more than 50 MB the search waits 240 ms** after the last change in the box, as upstream. A scope that was set in this time is not lost when a letter follows; upstream forgets it.
- **A scope moves with the text, also when the box begins anew**, as with Find pressed once more or F3 without a result. VS Code then takes it from where it was set: with five lines `a`, lines 2 and 3 as the scope and two lines put in above, Replace All changes lines 4 and 5, but lines 2 and 3 after one more Find.
- **A scope whose lines are gone** ends with the text. With "Find in Selection" pressed in the closed box and the lines deleted before the search, VS Code throws `Illegal value for lineNumber`, and nothing is found any more.
- **When all of the text is replaced, there is no scope any more**, and the state says so. Upstream searches everywhere, but keeps the scope in the state, so that the button stays pressed.

## The commands (`findController.ts`)

The scenario `findController` runs all commands but "Go to Match..." in VS Code's own `FindController`, with stand-ins for the widget. That one, and what the user is told, have tests. What is different there is in `correctController` of `parity/upstream/findController.ts`.

- **`FindController` is a contribution, and only the box is left out of it.** It says with `onDidAskForFocus` which field wants the keyboard, and the box says with `focusedField` which one has it. An application without a box still has F3 and the search for what is selected.
- **The four choices are in `IFindMemory`**, which an application can implement to have them after a start. Without one they are kept as long as the `EditorServices`, four booleans. Upstream has them in the storage of the workspace.
- **`IFindClipboard` is the clipboard that the applications of macOS share for what they search for.** It is asked when a search begins, with the option `find.globalFindClipboard`, and never in between.
- **Find with Selection (Cmd+E) finds several lines in a text with `\r\n` too.** VS Code searches for these line breaks in a text that has `\n` for the search, and finds nothing.
- **The clipboard for searches may answer late or fail.** The box searches on until the answer comes, where upstream has dropped the search already, so what the user does meanwhile counts: a scope that is switched on or off, also for Replace All right after it. If the box was closed meanwhile, it stays closed. An error is reported, and the search begins with what is there.
- **Replace has no key in an editor that is read-only.** Upstream takes the key and does nothing.
- **Find with Selection (Cmd+E) escapes what is selected when it searches for expressions.** VS Code does that for a word, but not here: with the expressions on, `a.b` and the line after it also find `axb` and the line after it.
- **An empty line at the end of a scope stays in it.** Upstream takes the line that a selection only touches away twice, in the controller and in the model. With `a`, an empty line and `b`, the first two lines selected and `^$` to replace, VS Code changes nothing.
- **Cursors that select nothing are left out of a scope.** Upstream takes them as empty scopes beside those of the other cursors.
- **Without a text the box does not open, and no field gets the keyboard.** Upstream gives it to the field of the box that is not shown.
- **"Go to Match..." needs an `IQuickInputWithText`.** Asking for a text is a part of its own, so that an application that can only show a list does not have to change. Without it the command is switched off.
- **Arguments of the wrong type are refused**, where upstream takes them as they are and fails later.

## An expression that takes long

A `RegExp` goes back and tries another way when something does not match, and nothing can stop it. With `(a+)+b` each `a` in the text doubles the time. In VS Code the window stands still then. Here no expression in the box holds up the editor for long, if the application gives `EditorServices` an `expressionSearcher`; fonaco has one, `expressionSearcherInBackground`, that uses another isolate.

- **First it is tried in the editor, for 30 ms.** `ExpressionCost` counts the steps of the worst text from the source of the expression. `SearchBudget` gives the `RegExp` only as much text at once as takes a million steps, or two million for one long line: 13 ns for each step on an M1 Pro as a rule, and 60 at most. It looks at the clock in between, so that the wait is 30 ms and at worst one such call more. So `foo.*bar.*baz` in a file of ordinary size is found as before. What has no bound, and a line or an expression over line breaks that is too much for one call, goes away at once. So does an expression that had to go before, after each edit, until it changes or the text is less than half as long.
- **The count of the steps is a bound.** 60000 random expressions in six texts took 60 ns for a step at most. It says too often that an expression has none, as for `(a|ab)*c`. It knows that `(foo|bar)*` and `([0-9a-f]{2})*` have only one way. What is longer than 16 characters counts more, as each place can go through all of it.
- **Beside the editor all of the text is searched, not up to 19,999 matches,** so that nothing has to be searched for in the editor afterwards: a move behind the marks and Replace All use the same places. Each takes 8 bytes. In 10 MB, nearly each character a match, that is 78 MB, and the peak was 113 MB above the text. They go with the next search and with the box.
- **What was found in the editor can have more behind the 19,999 marks.** A move there, Replace All and Select All Matches begin in the editor under the same limit of time, and go on beside it if that is not enough. Once all places are known, a move there goes from one of these to the next, as it does among the marks. Without them it looks anew from the cursor, and can find a match that begins inside of another.
- **The old marks and the old count stay for 100 ms,** so that nothing flickers if it is done by then. After that there are no marks, and "Searching..." stands in place of the count.
- **A letter in the box, an edit, another text and closing the box end it at once,** by the end of its isolate. On macOS and Windows, compiled ahead of time, the processor was free within 0.4 ms after that.
- **A move meanwhile is done when the matches are known,** the last one only. It is forgotten if the user moves the cursor, goes to another field, changes the replacement or leaves the editor before. The same holds for the jump to the first match after a letter in the box.
- **Replacing and selecting all wait for the matches too** if they are pressed in the first 100 ms, when the user cannot know of the search. After that their buttons are off, and their keys do nothing. If the replacement needs the groups of a match, it searches a second time, under the same limit, and changes the text only if it is still the same one; a single replacement only if its match is still selected too. Replace All is one step to undo.
- **After ten seconds it gives up:** no marks, no count, and "This expression takes too long." where the message about a wrong expression would be. These two texts have keys of their own, which no translation of VS Code has. An edit does not begin it again, which would keep the processor busy with each letter. Another letter in the box or the key Enter does.
- **In a browser it is as in VS Code.** A web worker would need a script of its own from the application.

## The box (`findWidget.ts`, `findOptionsWidget.ts`, the two histories)

Upstream's widget is one class that makes HTML. Here `FindBox` in donaco is what the box knows and does: its fields, its buttons with their names and keys, the count, the message about an expression, the histories, and the room above the text. `FindBoxView` in fonaco shows it. An application gives `CodeEditorView` a `findBoxBuilder` for one of its own, or for none, and a `findOptionsHintBuilder` for what is shown for a moment when an option changes with the box closed; the buttons can have other signs with `FindBoxView.iconBuilder`.

- **With the box closed nothing of it is left:** no widget, no room above the text, no marks, and nobody listens to the text. Upstream keeps the hidden widget and its listeners for as long as the editor lives.
- **It keeps the last 100 texts that were searched for, and 100 for the replacement**, those of up to 10,000 characters, in `IFindMemory`, for as long as the `EditorServices` live. Upstream has both in the storage of the workspace, without a limit for one text. A larger one stays in the box, but is not kept.
- **The room above the text is as high as the box with the 4 pixels above it**, 37 pixels, or 66 with the field for the replacement. Upstream leaves these 4 out, so that the box stands on the first line.
- **The box comes at once,** which is quicker and lighter, and meant so. Upstream lets it slide in from above in 200 ms.
- **What is under the box is moved out of it.** When the user goes to a match that the box covers, also to the one where the cursor is already, the text goes down until it is below; beside the box it stays, and also when the user scrolls the match under the box. VS Code has only the room above the first line for that.
- **A screen reader hears one sentence for a change**, the count or what is wrong with the expression. A line in it ends after 1000 characters.
- **The names of the buttons have the keys of the system**, as upstream, from the keys that the editor has at the moment.
- **The signs of the buttons are painted**, those for the options are letters. Upstream has them in the font of the codicons, which fonaco does not carry.
- **The keys in a field are those of upstream on each system.** Ctrl+Enter puts a line break in, also on macOS. Up and Down go through the history, but in a text with several lines only from its start and its end; with Alt always. Ctrl+Down, or Cmd+Down, goes into the text. While an input method composes, all of them belong to it.
- **The width that was set with the mouse stays for the editor**, also when the box is closed. A double click on the edge makes it as wide as the editor, or 419 pixels again.
- **"Find in Selection" keeps its lines when others are selected** and the field gets the keyboard again. So does VS Code.
- **Not ported:** the menus of the fields, which come with the context menu; the hint for help with a screen reader, which names a help that is not there; and which field had the keyboard last, which upstream keeps for a window that comes back. The view state of the box is left out too: it says whether the first line was moved down for the box, and the room is made anew here.
