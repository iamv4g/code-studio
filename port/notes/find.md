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
