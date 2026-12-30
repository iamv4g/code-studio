# Coloring by TextMate grammars

`packages/dextmate` colors code by the grammars that VS Code has. This is not in `src/vs/editor`: VS Code takes it from `vscode-textmate` and from `vscode-oniguruma`, which is Oniguruma compiled to wasm. The measure is the same tokens for the same grammar. So far there are the regular expressions, in `lib/src/regex`, the rules of a grammar, the scopes of a line, the loading of grammars, and the themes. `packages/avide_textmate` gives them to the editor, see [In the editor](#in-the-editor). What was compiled can be kept, see [Packed grammars](#packed-grammars).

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
- **A repeat does the same whether its body is short or long.** Oniguruma writes a body of up to ten instructions several times instead of making a loop, and the first of these copies may match nothing without an end of the loop: `(?:(||b)|[^b])+?$` says for `ca` that the group is empty at the start, and with some more alternatives that never match it says that there is none. Here it is what a long body gives. The same with `+`, `{2}` and `{2,}`: for `(?:^a*){2,}` in `aa` the wasm finds both letters with the short body, and the empty place at the start with a long one, as the port does. So the scenarios give the wasm more alternatives there, which never match; without them the nightly run of 2026-12-30 found one input that differs.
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
- **A block that is reached from its own captures and has only missing patterns** is left out. Upstream keeps it, or not, by which rule it comes to first: with `#A` and `#B` in the patterns of the grammar it keeps the block `A`, whose capture has `#B` and through it `A`, and with `#B` before `#A` it does not. A test in `tokenize_string_test.dart` holds what the port gives in both orders.

### Which rule a name means

A rule can have a `repository` of its own, which hides names of the grammar. In the grammars of VS Code only those for HTML, Ruby and Objective-C have one. Upstream makes each rule once, with the names of the place that comes first from the start of the file's grammar on. So a rule from outside gets the hidden names if a rule that hides them leads to it first, and keeps them for all places. That is a known fault there ("this should be inner!" in a test that is skipped), but it shows: in the HTML within Ruby or Pug the attributes of an unknown tag are looked up among those of `math`, in a file of HTML not, because `text.html.derivative` includes the rules in another order.

Rules that are made when a line reaches them come in the order of the text. `_FirstUses` therefore goes through the JSON in the order of upstream, only for names that some `repository` hides, and only as far as it has to.

### How it is checked

For each of the 84 grammars of VS Code 1.151.0, with all that it includes, the rules were compared with those that upstream makes: names, expressions, captures, and which patterns each one looks for in which order. They are the same, but for the three copies in Markdown. The grammars are not in this repository, so that this was done by hand.

## The scopes of a line

`Grammar.tokenizeLine` gives the tokens with their scopes and the state for the next line, as `tokenizeLine` of upstream does. What a theme and a language make of the scopes is in [The numbers of a token](#the-numbers-of-a-token).

- **A line that has used up its steps** keeps the tokens found so far. The last of them goes on to the end of the line, and the next line begins with the state that this one began with. VS Code does the same after its 500 ms. Only the first line of a file is an exception, which is the first one there again: here the second one is not, so that `\A` does not match in it.
- **A part of a match that is gone over by itself** ends the line for a while instead of being copied, and has the steps of the line. Upstream makes a new text of all before its end, and has no limit of time there. Each such part costs 100 steps, because parts within each other can double at each depth.
- **More than 200 such parts within each other** are given up in the same way. The rule of a group can match all of it again, without an end. Upstream throws when the stack is full, somewhere between 1000 and 2000 parts, and VS Code then has no colors for the line. Here the stack of Chrome is full at about 540 parts, and that of the VM at 960, and what is around the call needs some of it too. So a line with 201 to about 1000 loses its scopes from there on, which upstream has: with `\((.*)\)` and the grammar itself in the group it takes 201 parentheses within each other.
- **Other work than searches has steps too,** so that no line takes long with them: finding the injections for a scope, a name that has something of the text, and an end that has something of its start, which is an expression of its own.
- **An injection that is a block and not a list of patterns** ends the rule at work where its end matches, because upstream takes it so. There it throws if that rule is not a block, or in the line after. Here the rule then just ends, and that of the file stays. Upstream also throws when a capture is itself a block, with a `begin`, within a rule whose end has something of its start. Here it goes on.
- **Equal states give the next line the same tokens.** Upstream leaves two things out that the next line depends on, so that VS Code can stop too early after an edit. One is `beginRuleCapturedEOL`: behind a rule that begins with the end of the line `\G` matches at the start of the next one. The other is what the end of a rule is called, when its name takes something from the text and the name of its content stays the same.
- **A state has no places.** Where a rule began in the line, which finds a grammar that turns in a circle, is known only while the line is gone over. Upstream has it in the states and clears it before each line, in all of them.
- **Scopes are shared.** The same names within the same scope are one object, which also knows the injections for it. There are at most 1000 kept in one scope, because a grammar can take a part of the text into a name; then it begins anew, and equal scopes can be two objects.

### How it is checked

- The 95 tests of `tokenization.test.ts` run with the grammars of upstream. After each line the state is taken apart and put together again with `StateDifference`, as upstream does with `diffStateStacks.ts`.
- The scenario `textmateLines` makes grammars at random, up to three that include each other and two that are injected, and compares the scopes of a few lines, and whether a line ends as it began. It takes the patterns out of blocks that are reached from their own captures and have only missing ones, because upstream then goes by the order, see "The rules of a grammar". The owner agreed to this on 2026-12-29. About 1 input in 80 has such a block, and 1 in 72000 to 200000 showed the difference. Where a `repository` hides names, a few more blocks lose their patterns: about 1 in 10000 inputs has one whose rule upstream makes with other names. Missing patterns stay in the scenario, and so do blocks that are reached from their own captures.
- 51 real files in 26 languages, 112392 lines, have the same scopes as with vscode-textmate. They are not in this repository, so that this was done by hand.

## Loading grammars

`GrammarRegistry` reads a grammar and all that it can include, as `Registry.loadGrammar` of upstream does, because a line cannot wait.

- **A grammar is read as text and gets its form when a line reaches it.** Which others it includes is found in the text, by a search for `include`. Upstream parses all of them. For Markdown, which can include 69 other grammars of VS Code with 3.5 MB, the text and the search take 13 ms, and the parsing alone 31 ms. The text of those that no line has reached stays in memory. For all grammars of VS Code the search finds the same as the parsed form has. Only a word `include` that is itself written with escapes, as `"\u0069nclude"`, is not found.
- **All grammars that a rule names are read,** also where only a rule that nothing uses or the patterns of a capture name them. Upstream does not look into captures. There a grammar that only a capture names works if a file in its own language was opened before, and otherwise not. In VS Code this is so for CoffeeScript, SCSS, SassDoc and the messages of `git rebase`: the JavaScript in the examples of SassDoc has its colors here at once. It costs the reading of 40 to 277 KB more in these four, about 1 ms at most, and nothing in all others.
- **A grammar can be a property list in XML,** the old form of TextMate. VS Code has one, `source.js.regexp`, the regular expressions of JavaScript, for CoffeeScript, Markdown and LaTeX. Upstream goes by the ending of the file and takes all but `.json` for a property list. Here the text says it: one that begins with `<` is a property list.
- **A property list that is not right is refused with its place.** Upstream takes some of them for something: a list that ends too early is its last open part. What it reads without harm is read here too: a text that another tag closes, and a number with something behind it. Two escapes are read as XML has them, and not as upstream does: `&#x3C;` with a capital letter, and `&#38;lt;`, which is `&lt;` and not `<`. A date stays a text. No grammar of VS Code uses any of this.
- **A grammar that is not valid does not stop others that include it.** `onInvalid` is told, and its rules are left out. Upstream then loads none of them. For the grammar of the file `load` throws, as upstream does.
- **A grammar has the scope that it was asked for with,** whatever its own `scopeName` says. Upstream refuses the grammar of a file with another one, and leaves an included one out without a word. Where there is no grammar at all, `load` gives null, and upstream throws.
- **After an error a grammar can be read again.** Upstream keeps the error.
- **Only the grammars injected into that of the file are read.** Those for the included ones have no use, and upstream reads them too.

## Packed grammars

Until the first lines have their colors, nearly all time goes into reading the JSON and into reading and compiling expressions. `packGrammar` does this once and gives bytes, which `GrammarRegistry` takes in place of the text: `readPacked` beside `read`. Upstream has nothing like it.

- **A pack is a copy and never a source.** The JSON stays what a grammar is, and a pack has all of it, one to one. Whoever keeps packs makes them: an app when it is built, with the command of `dextmate`, or once when a user adds a grammar. The library opens and writes no files. An app that ships only packs of its own build needs no text beside them: they have its version.
- **What cannot be used is noticed before the first line,** and the text is read instead: another mark at the start, another version, another length, or a checksum that is not right. `onUnusablePack` is told, so that an app can make a new one. This happens for all packs that a grammar can reach when it is loaded, because in the middle of a line nobody can wait for a text. One changed byte is always found.
- **Whether a pack belongs to the text that is there now** only the app can know, by the version of the extension or the time of the file. A grammar for which there is no text any more would still have its colors if the app hands out its pack.
- **A pack is trusted as the code of the app is.** Its programs run without a check of where they jump. A checksum finds what broke, not what someone made on purpose, so that a pack must never come from outside, such as with an extension.
- **The version belongs to the sources of the library.** A pack from another compiler would give wrong colors without a word, and no test finds each such change: one with every instruction and a few large grammars did not notice more than ten of the changes that were tried. So `tools/pack_version.dart` works the version out of all files of `dextmate`, and `dart run tools/check.dart static` fails when it is old. Also a change that no pack would notice makes a new one, which only costs an app the packing.
- **Only what a line needs is read out.** Of the tree an object at a time, and an expression when a rule with it is. Each rule is still one object, which is what tells rules apart.
- **An `end` with something of its start in it** has no program in a pack, because its expression is only known in a line.
- **`\p{Greek}` and other scripts** have the version of Unicode of the program that made the pack. No grammar of VS Code has one.
- **It takes more room than the text:** 1.4 times for the 84 grammars of VS Code, and 4 times when both are compressed, because a program compresses badly. An app that loads its grammars over a network should load the JSON, pack it there and keep the pack.

### How it is checked

The tests of `tokenization.test.ts` and the files of `themes.test.ts` run with the texts and with packs, on the VM and in Chrome, and so does the scenario `textmateLines`. An expression with each instruction comes back with the same program. All 84 grammars of VS Code come back as they were. They are not in this repository, so that this was done by hand.

## Themes

`TokenTheme` says how a scope looks, from the rules of a theme. Those are the `settings` of a theme for TextMate, which VS Code calls `tokenColors`.

- **A theme stays the JSON it was read from,** as a grammar does. A value of a wrong type counts as missing. Upstream throws for a setting that is null, and for a list of scopes with something that is not a text.
- **What a rule does not say is null** for the fonts, and `FontStyle.notSet` or the number 0 for the rest. Upstream has an empty text and 0 for fonts, and mixes them with null.
- **A scope inherits in two ways,** which are easy to confuse. Within the theme `a.b` has what is said of `a`, and that is worked out when the theme is read. What is still open then comes from the scope around it in the line.
- **The font of the whole text counts for each scope that has none,** also within one that has. A color does not: it goes on inward. And of two settings without a scope the later one takes the font of the other away, even if it has none itself. Both are so in upstream.
- **Which of two rules is more exact is no real order** when some have a `>`: a rule can be equal to two others that are not equal to each other. The result then depends on the way of sorting, and so on the engine that runs upstream: Node 26.5 and VS Code 1.151.1 sort 8 to 15 rules in two ways. The port puts one rule after the other into its place by halves, as VS Code does with up to 11. In 40000 themes with 2 to 10 rules for one scope, many of them with a `>`, it gives what the code of upstream gives when it runs within VS Code. Node gives something else in 5 of them.
- **A number that is too large for its place in the 32 bits** loses its upper bits. In upstream it runs over into the next place, so that the color 512 changes the one behind the text. There is room for 511 colors in front and 255 behind.
- **A color map can have its colors in small letters.** Upstream does not find those. One in capitals wins, as it does there.

### How it is checked

The tests of `themes.test.ts`, 72 of which color a whole file with 14 themes, and the scenario `textmateTheme`, which compares random themes, color maps and scopes, and the numbers for a token. One helper of upstream compares only the color maps of two themes, because it takes the rest of what it expects from the theme that it tests. The ported test compares all.

## The numbers of a token

`TokenEncoder.encode` makes the numbers that an editor takes from the scopes of a line, and its fonts. In upstream this is `tokenizeLine2`.

- **The theme and the language stand outside of the grammar.** A `TokenEncoder` has both, and the `Grammar`, the registry and the states know nothing of them. In upstream they are in all three, so that after another theme each line has to be gone over again from the first one on, and a grammar has only the language with which it was loaded first. Here the scopes of a line give the new colors at once, and several languages can share a grammar.
- **What a scope looks like is worked out once** and kept in it, for the encoder that came last. Scopes are shared, see above, so that a token mostly costs only a look into its scope. With two encoders in turn it is worked out each time. What a name says is kept in the encoder, for 5000 names at most.
- **What rules and selectors want around a scope is not looked for again in each one.** A scope knows how much of each list of names is there, and that is as much as in the one around it, or one more. So it does not matter how many scopes are within each other. Only a rule with a `>` has to look, at 1000 scopes at most. Upstream goes over all of them for each token, so that a rule such as `x b > a` counts there however far out the `x` is. Here it does not count when more than 1000 scopes are between.
- **Fonts go no further than the line,** and no two of them have the same place. In upstream the last one can have the end of the line, and where a grammar goes back within a line the font does, too.
- **`StateDifference` keeps the rules** of the states and no numbers for them, so that it cannot be sent to another isolate. States of two grammars have no difference and throw, where upstream gives one that cannot be used.
- **Letters written from right to left** keep tokens apart that look the same, as in upstream. The test for them is that of `donaco`, copied because this package cannot use that one.

### How it is checked

The files of `themes.test.ts`, and the scenario `textmateColors`. It takes the grammars and lines of `textmateLines` with other names, and adds themes, languages, types of tokens and selectors for brackets.

The 51 real files in 26 languages, with the grammars, the settings of the languages and all 19 themes of VS Code 1.151, have the same numbers as with upstream in each of their 112392 lines. They are not in this repository, so that this was done by hand.

## In the editor

`avide_textmate` makes a tokenizer of `donaco` from a grammar. In VS Code the workbench does this, in `services/textMate`, which is not in `upstream/`: the port follows it by what it does. An app says for each language what an extension says in the `grammars` of its `package.json`.

- **A grammar is read when the first text in its language is opened,** as in VS Code.
- **A grammar can come after its text.** Each language is asked for only once, when its first text is opened. So `ILanguageService` has a question that upstream does not have, `hasRequestedRichLanguageFeatures`, and a language that is added later is read at once if a text waits for it. In VS Code the coloring keeps a list of what was asked for since it was made, and knows nothing of what was before: there the workbench always makes it first. In an app the order is easy to get wrong, and nothing would show why there are no colors. So it is with a text that has a language which is registered later.
- **An error leaves a language without colors,** and `onError` is told. Adding the language again after an error of its own grammar reads that one again. What was not there, or was included and not valid, is not read again: for that an app makes a new coloring. A grammar that is not there gives no error, as in VS Code.
- **A line of 20000 characters or more has no colors,** and the next one goes on as if it was not there. It is the number of `editor.maxTokenizationLineLength`, which is one for all languages here.
- **The colors of text and background come from the editor** and not from the rules of the theme: a rule without a scope does not count, as in VS Code. Without them a text would be black on white.
- **VS Code adds colors for `token.info-token`** and three more scopes to a theme that has none for them. They are not here: no grammar that comes with VS Code gives these scopes, and an app can put them into its theme.
- **Another theme colors all lines anew,** from the first one on, as in VS Code. With the scopes of all lines kept it would need no search, see [speed.md](speed.md), but they would take memory all the time. The same theme again changes nothing; VS Code also compares the rules of two themes.
- **No worker.** VS Code colors in the background in a web worker. Here it is the tokenizer of `donaco`, which works while the program has nothing else to do.
- **The fonts of tokens are not shown yet.** A theme can give a scope a `fontFamily`, a `fontSize` and a `lineHeight`. In VS Code only the worker hands them on. The tokenizer without one drops them, here as there, see [#333](https://github.com/iamv4g/code-studio/issues/333). No theme that comes with VS Code has any. The colors of such a theme are right.
- **The tokens have the same 32 bits in both packages,** so that nothing is translated. The tests of `avide_textmate` read them with the editor.
