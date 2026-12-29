# Coloring by TextMate grammars

`packages/tonaco` colors code by the grammars that VS Code has. This is not in `src/vs/editor`: VS Code takes it from `vscode-textmate` and from `vscode-oniguruma`, which is Oniguruma compiled to wasm. The measure is the same tokens for the same grammar. So far there are the regular expressions, in `lib/src/regex`, and the rules of a grammar.

## The regular expressions

- **An engine of our own, in Dart.** The grammars are written for Oniguruma. `RegExp` lacks possessive repeats, `\G`, calls of groups, absent functions and most looks behind, and a wasm runs in a browser only.
- **The parts:** `oniguruma_reader.dart` reads the syntax into a tree, `oniguruma_rules.dart` finds what Oniguruma rejects, `compiler.dart` makes a flat program of numbers, and `machine.dart` runs it. `expression.dart` knows where an expression can match, and `scanner.dart` finds which of many matches first, which is what a grammar asks. Only the first two know the syntax of Oniguruma. The directory imports nothing from the rest of the package nor from `donaco`, which `tools/check_port.dart` holds.
- **A flat program, not a tree of objects.** Both were measured with six files: the program takes 1.3 times the instructions and 0.92 of the cycles. It needs no stack of Dart, can count its steps, and can be stored.
- **Unicode has the version of Oniguruma,** not that of the SDK, so that each platform gives the same. `tools/unicode_tables.dart` makes the tables from the sources of Oniguruma, and `--check` compares them. Only the scripts and the properties of emoji come from the SDK, `\p{Greek}`: no grammar names one.

### No expression can hang the editor

- **`Machine.stepsLeft` counts the work of a search**: each choice that is taken back, and each character on the way from there. When none are left, the result is `MatchResult.gaveUp`. Whoever searches sets it, 50 million by default, which take 0.2 to 1.4 seconds compiled ahead of time on an Apple M1 Pro. A search that needs more than 128 MB for its choices gives up, too.
- **It does not give up where VS Code colors.** In 51 files in 26 languages one match took 6456 steps at most, and all of one line together 26777, with the places that are only passed. No line took more than 224 for each of its characters. VS Code colors no line of more than 20000 characters unless a setting says so, which are 4.5 million.
- **An expression has 10 million steps at one place, and a line 50 million** for all of its expressions, which `ScannedLine.start` takes as `steps`. A place that is only passed counts as one. An expression that needs more at one place is left out in the rest of the line, and the others go on. When the line has none left, the scanners find nothing more in it. A scanner that has to go over the same places in each search, because its expressions depend on where that begins, ends the same way. On an Apple M1 Pro twelve expressions, each of which would take hours, end after 0.7 seconds.
- **VS Code has two limits.** Oniguruma goes back at most 10 million times in a match. Then nothing matches, on a line of 1000 bytes and more only this expression, and the line goes on without it. Beside it `vscode-textmate` looks at the clock between two matches and leaves the rest of the line without tokens after 500 ms. The steps of a line take the place of the clock. An expression that has given up stays out for its line also when another line is searched between.
- The number of steps does not depend on the machine, so that the same line has the same tokens everywhere.

### Different from Oniguruma on purpose

What is said of Oniguruma here was seen in the wasm of `vscode-oniguruma` 1.7.0. "No grammar" means none of the 5888 expressions in the grammars of VS Code.

- **A repeat before `\R` or before a condition works.** `(?:\\.|\w)*\R` matches `ab` and a line break. The wasm finds nothing: it takes the head of the first alternative for what always stands next. `\R+` and `(?(a)a|b)+` have the same fault there.
- **A look behind at the end of a long line sees what stands there.** In a line of 1000 bytes or more the wasm finds nothing for `(?<=a)\z` behind `a`, and `(?<!a)\z` matches there: it goes to the end at once and then takes the start of the search for the end of the text. In a shorter line it is right. No grammar has an expression that can only match at the end and looks behind there.
- **Half of a character of two units is no character.** Only a search that starts within one sees the half. The wasm then begins at the whole.
- **An expression that is not valid throws a `FormatException`.** `createOnigScanner` never throws, because the check was optimized away when the wasm was made. The scanner is then empty or has a wrong expression in it.
- **A group without a match is at -1.** The wasm says 4294967295, or the length of the text if that is not all in ASCII.
- **What begins with `.*` is only tried where the search begins and behind line breaks, on each line.** Oniguruma does it on lines of less than 1000 bytes. `(?!a).*b` therefore matches elsewhere in a longer line. The same for `(?m:.*)`, which it only tries at the start of the search, is not ported.
- **A look behind of several repeats that can all be empty works**: `(?<=a?b?)`. In the wasm it silently fails to compile, and then matches emptily. No grammar has one.
- **`\b` in a look behind of several lengths looks where it stands.** Oniguruma looks at a wrong place when a repeat is in front of it, and at the start of the text its answer hangs on the order: `(?<=cc?b|\b)` matches there and `(?<=\b|cc?b)` does not. Here neither does. One grammar has it, `(?<=\brange\b|…)`, and gets the same tokens.
- **`(?<=\R)` matches behind each line break,** in the wasm only behind `\r\n`. No grammar has it.
- **A repeat does the same whether its body is short or long.** Oniguruma writes a body of up to ten instructions several times instead of making a loop, and the first of these copies may match nothing without an end of the loop: `(?:(||b)|[^b])+?$` says for `ca` that the group is empty at the start, and with some more alternatives that never match it says that there is none. Here it is what a long body gives.
- **A group in a repeat of a fixed count is taken back** when the repeat goes back. The wasm leaves it as it is, and it can then end before it begins: `(?:(b|[^b]|)){2}b` on `b`.
- **`\K` in a look ahead can set the start behind the end.** Then both are at the end, as in Oniguruma.
- **`(?i)` finds more:** `(?i:sss)` matches `ssß`, and `(?i)(ß)\1` matches `ßẞ`. The wasm misses letters that take another number of bytes, also in a look behind. In a set, `(?i)` takes a letter that folds to several, such as `ß` for `ss`, only when the set does not have the first of them.
- **A reference to a group in that group never matches,** and `(?(1)…)` there never has it, also in later rounds. With calls the wasm mixes the new start with the old end.
- **Absent functions within each other** give other results. The tests of Oniguruma say of its own that they are strange.
- **A look behind that begins with a repeat has several lengths,** and so ends where it stands. Oniguruma often leaves out all rounds but the least at its start, `(?<=a?b\b)` is then `(?<=b\b)`, has one length and sees what follows. No look behind of the grammars, of 2973, begins with a repeat.
- **A look behind that calls a group with `(?~|…)` is not valid.** The wasm accepts some.
- **`(?~|…)` in a `(?!…)` ends with it.** In the wasm the text stays cut off for all that follows, so that `(?:(?!(?~|y)a)b|ay)` does not match `ay`. No grammar has `(?~|`.
- **Not supported,** with a `FormatException` that says so: callouts, `\X`, `\y`, `\Y`, the options `C`, `I` and `L`, and references with a level. Of the names of properties, those of blocks, `\p{InBasicLatin}`, short names of scripts, `\p{Latn}`, and rare ones such as `\p{Cased}` are unknown. No grammar has any of them.
- **Less than Oniguruma takes:** groups within each other to a depth of 249, there about 2000, because the stack of a browser is small, and the deepest expression of a grammar has 28; and groups that call each other so that the number of ways doubles again and again, which there takes as long as it takes.
- **A little that Oniguruma refuses is valid here,** and the other way around: bytes such as `\xe0\x80\x80` that are no right UTF-8, `(?:a{100000}){21474}`, a look behind that begins with a repeat of up to more than 65535 times, `(?<=a{1,65536})`, and `(?i)(?<=\1)(ss)`.

- **In a line of 1000 bytes and more the wasm orders matches by where they start,** in a shorter one by where they were tried, which differs with `\K`. Here the place where it was tried counts in each line.

### Rules that are easy to get wrong

- In `X+` the first round belongs to the loop: if it matches nothing, the loop ends. A loop also goes on when a group changed that something outside refers to, or something inside, unless it is the first of its sequence or alternation all the way up to the loop: `(?:(x|\G|b\1)){2,}?a` matches `xa`. That is a slip of Oniguruma, which does not write down where the others belong, but a grammar would get its matches by it.
- An assertion or a look cannot be repeated, `(?:^)*`, not even as one of several alternatives. `(?i:^)*` can.
- `{3,2}` has the numbers swapped and is possessive. A `?` behind it is a repeat of its own.
- `\x80` to `\xfd` alone are bytes. In a class those from `\x80` to `\xbf`, `\xfe` and `\xff` are valid and match nothing. `\400` keeps one byte, and in a class it is not valid. A class `[\x00-\xff]` therefore has only ASCII.
- `\x{d800}` matches a lone surrogate. Code points to `\x{13ffff}` are valid, in a class to `\x{1fffff}`, and those above U+10FFFF match nothing.
- Of `(?:ab){1}*` only the `b` is repeated, as if the group was not there, but of `(?:a\nb){1}*` all: Oniguruma has made one string only of letters that stand for themselves.
- `[a-[b]]` is `b`. `{0}` around a group that calls itself without an end makes it valid.
- An assertion alone in a group cannot be repeated either, `(?:^)*`, but in a condition the first group can: `(?(1)(?:^)*a)`. Behind `{1}` it cannot any more.
- Only the first letter of the name of a group is looked at, in `\k<…>` all of them.

### How a scanner finds a match

- **It goes over the line from the left** and tries at each place the expressions that can match there, in their order. The wasm does the same on a line of less than 1000 bytes; on a longer one each expression searches by itself and remembers its match.
- **Tables say which can match.** They are by what is before the place (the start of a line, a letter of a word, anything else) and by the character there. In a word or in blanks also what stands behind them counts: at `foo` before `=`, `\w+\(` is not tried. A table is filled when a line needs it.
- **What a line does not have is asked once for the line.** An expression names up to three sets of characters of which each match has one, the rarest it knows. Without one of them in the line it is never tried.
- **The end of a word or of blanks is kept** until a search leaves them, so that many matches in a long one do not each look for it.
- **The first match behind the start is kept.** Searches in a line go from left to right, and most begin before the match that the last one found. Only what `\G` within a look behind or an absent function finds depends on the start.
- **A program is made when an expression is tried for the first time.** Most of a grammar never are.

### What makes it fast

- One case with `a || b` in the large `switch` makes the compiler of Dart write a chain of comparisons in the place of a table of jumps. Each instruction therefore has its own case.
- The compiler reads what no case changes before the loop, for all cases. Rare instructions are therefore in a method of their own, `_runOther`.
- The registers of the machine have constant places, and characters outside of ASCII go through methods that are never inlined.
- On the web `~x` has no sign. The program compares with `~x` of a constant, never with a negative number.
- On a machine that does other work the time says little. `/usr/bin/time -l` counts instructions and cycles.

### How it is checked

- `oniguruma_test.dart` runs `test_utf8.c` of Oniguruma, 1438 cases. It is in C, so that `check_tests.dart` does not know its names: the cases with another result, and those that are not supported, are in the test with their reasons, and it counts all of them. Six more have bytes that no string can have.
- The scenarios `regex`, `regexScanner` and `regexSyntax` compare expressions at random with the wasm: the matches of one, which of several is found in searches one after the other in a line, and which are valid. The wasm crashes for some expressions, which the scenarios do not make; a new one is loaded after that. When an expression takes the wasm too many steps, so that it finds nothing at all, `regexScanner` takes what the others find alone.
- The expected results in `compiler_test.dart`, `oniguruma_rules_test.dart` and `oniguruma_reader_test.dart` were taken from the wasm.

## The rules of a grammar

- **A grammar stays the JSON it was read from.** `RawGrammar` and `RawRule` are extension types over the maps, and nothing writes to them. Upstream copies each grammar and puts the numbers of the rules into the copy. A value of a wrong type counts as missing, and `null` too. Upstream throws for some in the middle of a line, and takes others for something: `null` is an empty object there, so that `applyEndPatternLast: null` is true. The grammars of VS Code have neither.
- **A rule is made when a line reaches it,** and so is an expression, and another grammar is read only then. Upstream makes all rules of all included grammars at the first line. That was most of the time until the first lines had colors.
- **A rule has no number.** It is the object that counts, so that nothing depends on the order in which rules are made.
- **An expression that is not valid is left out,** as if its pattern was not there. In VS Code a rule with one finds nothing at all, because the scanner is empty for all of them, see above. No expression in the grammars of VS Code is refused.
- **A name in upper or lower case,** such as `${1:/downcase}`, has the letters that Dart gives outside of ASCII. On the VM these are not always those of JavaScript, see [base.md](base.md).
- **Where a pattern includes a whole other grammar that is there, it counts as there,** also when all patterns of that grammar are missing. Only this keeps a grammar from being read too early. Upstream leaves out a block in which nothing else stands. No grammar of VS Code is like that.
- **A pattern that includes itself in a circle** gives nothing new. In upstream it is an endless recursion.
- **What an injected grammar includes is made for it alone,** with that grammar as its `$base`. Upstream makes each included grammar once for the file and all that is injected, with the `$base` and the hidden names of the place that came first, so that an injection can change what the rules of another one mean. Its `$self` is also a second rule there, which can look for names in a grammar that includes it back. In VS Code only the formulas in Markdown are included by several injected grammars: their rules exist three times and are equal.
- **A block that is reached from its own captures and has only missing patterns** is left out. Upstream keeps it, or not, by which rule it comes to first.

### Which rule a name means

A rule can have a `repository` of its own, which hides names of the grammar. In the grammars of VS Code only those for HTML, Ruby and Objective-C have one. Upstream makes each rule once, with the names of the place that comes first from the start of the file's grammar on. So a rule from outside gets the hidden names if a rule that hides them leads to it first, and keeps them for all places. That is a known fault there ("this should be inner!" in a test that is skipped), but it shows: in the HTML within Ruby or Pug the attributes of an unknown tag are looked up among those of `math`, in a file of HTML not, because `text.html.derivative` includes the rules in another order.

Rules that are made when a line reaches them come in the order of the text. `_FirstUses` therefore goes through the JSON in the order of upstream, only for names that some `repository` hides, and only as far as it has to.

### How it is checked

For each of the 84 grammars of VS Code 1.151.0, with all that it includes, the rules were compared with those that upstream makes: names, expressions, captures, and which patterns each one looks for in which order. They are the same, but for the three copies in Markdown. The grammars are not in this repository, so that this was done by hand.
