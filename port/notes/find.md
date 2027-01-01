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
- **A replacement is made in each of several scopes.** Upstream only looks into the first one for the match to replace.
- **A scope of whole lines is cut only when it is set.** Upstream takes the last line away with each new search if it is empty, for it looks as if the user had selected up to its start.
- **Scopes that share some text are one**, for a match in both would be there twice, and out of order. This also holds for whole lines: of two selections that end and begin on the same line, both take all of it.
- **A whole word is looked for with its line around it.** For Replace upstream searches the text from the cursor on, so with the cursor behind the `x` of `xab ab` it takes the first `ab` for a word, selects it, and replaces it the next time.
- **Replace in a text that is read-only** goes on to the next match, as upstream does for most replacements. With an empty one, or one that begins with the match, upstream stays where it is.
- **Find Previous behind the last mark** looks backwards line by line. An expression over line breaks has to be followed from the last mark on, which took 150 ms for the last match of 300,000 lines on the VM; upstream needs 6 ms, but finds another match.
- **In a text of more than 50 MB the search waits 240 ms** after the last change in the box, as upstream. A scope that was set in this time is not lost when a letter follows; upstream forgets it.
