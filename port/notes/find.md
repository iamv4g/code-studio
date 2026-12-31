# contrib/find

What the find box does in the text of an editor. Each fault of VS Code below was tried in the installed 1.151.1 on 2026-12-31, with the control that stands beside it.

## What takes the place of a match (`replacePattern.ts`, `replaceAllCommand.ts`)

- **`ReplacePattern` has a list of sealed pieces**, a fixed text or a group with what `\u`, `\U`, `\l` and `\L` before it do to its letters. Upstream has two states and a piece whose fields are null in turn.
- **The signs for the case work on whole letters.** `\u$1` makes `𐐀x` of `𐐨x`; VS Code leaves it as it is, and makes `Foo` of `foo`. `\L$1` and `\l` give the sigma its form for the end of a word, as Transform to Lowercase does in both editors; VS Code changes one unit after another and writes `οδοσ` for `ΟΔΟΣ`. An emoji counts as one letter for `\u`, not as two. The same holds for "Preserve Case".
- **A `$` that begins nothing leaves the sign after it alone.** `x$\ny` puts a line break behind the `$`. VS Code takes the `\` together with the `$` and writes `x$\ny` as it stands, while `x\ny` gives the line break.
- **`ReplaceAllCommand` sorts only what is out of order**, and joins ranges that touch each other in one pass.
