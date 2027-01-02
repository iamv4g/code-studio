# Speed

The aim: faster than upstream, compiled ahead of time and on the web, compared with upstream in Node. What a user does counts first: open, type, undo, search, scroll. It is an aim and no gate. What stays behind has its reason here, or is under "Open".

## How to measure

`dart run parity/bin/benchmark.dart NAME [RUNS [ONLY]]` runs the same work in upstream, in the port compiled ahead of time and in the port on the web, in turn, and gives the median of the runs, the smallest and the largest. The rows `check` have to be equal on all sides. The programs are in `parity/benchmark`.

- Measure on a quiet machine. Other work shifts the sides differently.
- Measure small and large inputs. A gain at 100 can hide a cost that grows with the square.
- **A substring of V8 is a view of the text and copies nothing;** the VM copies it. A row that only asks for the length of a line counts the copy on one side alone. The rows that read the characters are the fair ones.
- **On the web, ask for the profile without minified names:** `dart compile js -O4 --no-minify`, then `node --cpu-prof`.
- **A profile ahead of time, on macOS:** compile the benchmark both as `exe` and as `aot-snapshot`, with `-Donly=ROW`. `sample` on the running program gives addresses without names, and `nm -n` on the snapshot has the names. The two differ by one constant offset, a multiple of 16 KiB: try all of them and take the one with which the samples fall on functions of the benchmark. A wrong one also gives names, only senseless ones.
- **Compare two states in one run,** each compiled to a folder of its own and started in turn with upstream. Numbers of two runs differ by more than many a gain.
- **Do not hand over a generic method as a function,** as in `list.forEach(store.add)`. On the VM that is a call into the runtime, about 260 ns each time.
- **Prepare numbers before the clock starts.** `%` on numbers above 2^31 took 30% of one row on the web.

## What is known of the platforms

Dart 3.14.3 and Node 26.5 on an Apple M1 Pro.

- **`String.fromCharCodes` of a part of a `Uint16List` is slow on the web:** 1145 ns for 25 characters, against 5 ns for a substring. The SDK goes through `skip` and `take` and checks each character. Only `Uint8List` and plain lists have a short way. On the VM it takes 123 ns, a substring 14 ns. To read a text of 1000 characters from the bytes of a change took 15.7 µs on the web and 5.8 on the VM. Through a `Uint8List`, if all characters have one byte, it takes 6.1 and 1.0. With other characters a plain list takes 6.4 µs on the web, but 5.8 on the VM, where a `Uint16List` takes 4.2. That is with such a character near the start: up to the first one the text is read twice. The text of a part of a drawn line is put together from such a list on the VM and from joined texts on the web; joined texts took 1.1 to 1.8 times as long on the VM, the list 3 times on the web.
- **`+` of two strings is a call into the runtime on the VM,** 50 to 70 ns. `StringBuffer.write` takes 14 ns, but `toString` copies.
- **A line in several pieces is joined by copying on the VM.** V8 only links the parts. The cost is linear: each part is copied out of its buffer (a long one from blocks, see "A long line in several pieces" in model.md), `StringBuffer` keeps the parts, and `toString` copies them once more into the line. A list of code units of the known length would save one copy, but making a string of it costs more than that: 123 ns for 25 characters. For 3 parts `StringBuffer` takes 125 ns, `List.join` 72 ns and `+` 105 ns on the VM; on the web 10, 105 and 9 ns. `+` is faster for 2 or 3 parts but quadratic in their number, so that the port keeps `StringBuffer`.
- **An iteration with `sync*` is slow on both.** An iterator class of its own for `LiveMap` took the row "map with 2" from 132 to 69 ns on the VM and from 139 to 99 ns on the web.
- **A view of a typed list is slow to make on the web.** To write and read a text change made six of them, and took 571 ns; with fewer it takes 339 ns.
- **A number from 2^31 on is an object on the web,** also in a field. A `Length` from line 32 on is one. The tokenizer of the brackets added up the offset of each token; now it is only made where someone asks for it. Together with a record for each line that was read, which went away too, this took 20% of the time to open 100000 lines.
- **A result of numbers from 2^31 on can stay a floating-point number, also when it is 1.** A difference and `%` do that, `&` and `~/` do not. The first one that comes into a field makes V8 keep this field as an object of 16 bytes in every object of the class from then on. One such column did it for all ranges, see "Memory". `%IsSmi` in Node with `--allow-natives-syntax` tells the two apart, and `--trace-generalization` names the line that changed a field.
- **A small typed list is costly on the web too.** The tokens of a line without tokens are such a list with two numbers. Lines of the same length now share it. In V8 each one takes 200 bytes beside its numbers, 104 for the list and 96 for the buffer that always comes with it. So many small ones belong into a large one, see `TokenBlocks` in [tokens.md](tokens.md).
- **A closure costs where it is not reached,** if it holds a variable of the function around it: the VM makes room for it at the start. In a function that runs for each token, the part with the closure goes into a function of its own.
- **V8 counts the memory behind a dead typed array only with the next collection** as free. Collect twice before you read `external`.
- **The rows of a benchmark on the web can shift through the size of the heap alone.** To open 100000 lines took 4 ms longer in `user_actions` after the tokens came into blocks, also in functions that they do not touch. With a young generation of one size (`--min-semi-space-size=64 --max-semi-space-size=64`) most of it was gone, and in a new process all of it.
- **`%` on numbers from 2^31 on is slow on the web,** more than twice as long as a division, a product and a difference.
- **A typed list is slow to allocate on the web.** With two of them for each line, to add the semantic tokens took 515 ns in one run, with one 190 ns. On the VM a list that grows and closures are the slow part: 344 ns, and 141 ns without them.
- **To start a timer again and again takes 2.5 to 2.9 µs on the VM in a loop,** measured alone on 2026-12-25, and V8 takes less than 0.5 µs with all else that a scroll does. In a program that sleeps between two steps, as an editor does, it was 9 to 17 µs for the first timer of a step, and only 0.1 to 0.4 µs for each further one (2026-12-26, 10 pauses at once). The VM has to wake the thread that waits for the next timer, and only when that one changes. An estimate for several pauses with each key must not multiply the first number. **Do not let a timer go on instead, to save the new one.** It was tried twice. On 2026-12-31, with one pause that began again every 30 ms, on an M1, 10 s and 5 runs each, the whole process took these millions of cycles more than without a pause: for 50 ms 17 with a new timer each time and 29 with one that goes on, for 200 ms 21 and 10, for 500 ms 20 and 6. So a long pause alone would gain. But with each key and each scroll a pause of 50 ms begins too, and beside that one the pause of 500 ms took 64 in both ways, against 61 without it.
- **To move records within a list is slow on the VM.** `removeAt(0)` on a list of 50 records took 28 µs ahead of time (2027-01-01, M1 Pro): `List` asks for each one that it stores again whether it is of the type of the list, and for a record type that goes into the runtime, about 0.6 µs each. With a class it is below 0.3 µs for all 50. `CursorUndo` did that with every move of the cursor, which took 25 µs and takes 0.9 now. Keep records out of long-lived lists that shift; to append and to read them costs nothing of the kind.
- **`-x` is `-0` for 0 on the web,** a floating-point number. V8 then keeps the field that it is added to as one, for all objects of the class. In the interval tree one such place made filling a tree of 30000 nodes take almost twice as long. Write `0 - x`.

## Behind upstream for a reason

- **Edited lines, ahead of time:** a line that was edited in one place has 2 or 3 pieces. To find and join it takes 1.6 times as long as upstream in a large file and 2.8 times in one of 100 lines, and 1.4 to 1.6 times with reading its characters in the small one. This is the copy above. On the web such a line takes 1.3 times as long in the small file and less than upstream in the large one. A line that nobody edited is read faster than upstream.
- **To fire an event, ahead of time:** 3 to 5 ns more for each listener. The call of a closure is not inlined, and the value is checked against the type of the listener, because emitters of different types may share a queue.
- **A move of the cursor while a key is held, ahead of time:** 3 to 4 µs and not 1.1, because the pause before the frames around brackets starts anew and the VM takes long for a timer, see above. It is 30 times in a second, and a move that comes alone starts none.
- **Stores and maps of disposables:** the port has a list with a hash table, and a map with a linked list, where upstream has the `Set` and the `Map` of V8. A store with 2 elements is as fast as upstream on the web. One with 100 takes 1.5 to 1.6 times as long on the VM, and a map with 2, which has to allocate an entry for each key, 1.8 times on the VM and 2.6 times on the web. The collections of Dart cannot change while something iterates over them.
- **To compress a character into the change before it:** 2.5 to 2.9 times as long as upstream on the VM and 1.7 times on the web, that is 40 to 120 ns more. The VM copies each part, and `+` is a call into the runtime. Typing, an input method and deleting backwards do not take this way any more, see [model.md](model.md); what is left are edits in other places of one undo element.
- **To push an element onto the undo stack:** 23 to 29 ns more on the VM, 14 to 19 ns on the web, once for each step of the undo stack. An element is an object with two lists.
- **To write tokens and read them:** 1.7 times as long on the web, where each line needs a view, see above.
- **To set the tokens of a line, on the web:** 1.08 to 1.21 times as long, 13 to 22 ns more than before the tokens came into blocks. They are copied once more, for a third of the memory, see "Tokens" and "Memory".
- **Regular expressions of the VM** are 5 to 16 times slower than those of V8. This is seen in the brackets that have letters, in each search of the text model with an expression (4 to 11 times as long), in one without regard to case, and in the word at a position (3 times).
- **Myers alone, where little has changed in a very long sequence:** 1.3 times as long ahead of time and 1.5 times on the web with 100 changes in 100000 elements, 63 to 97 µs more. It goes along the equal elements once more at the end, because it keeps only the steps, which takes much less memory and is 2.6 to 4.8 times as fast where much has changed. A whole diff of 50000 lines, of which this is a small part, takes less than half as long as upstream.
- **To make the expressions of a grammar, for its first lines:** a scanner of 25 expressions that sees one line takes 1.11 times as long as upstream ahead of time and 2.09 times on the web, 40 and 390 µs more. With 21 lines it is 0.81 and 1.39 times. Oniguruma compiles in C. Here an expression is compiled when it is first tried, and what is known of it beforehand saves the tries later. See "Which of many expressions matches first". With a pack nothing is compiled, see the next line.
- **A new grammar with its first line, only when it comes from its JSON:** 1.24 times as long on the web, 0.14 ms more, for the same reason. Of the grammars of VS Code 10 of 26 take longer ahead of time and 16 on the web. With packs none does by more than 0.01 ms. An app that brings its grammars packed has this always, and a grammar that a user adds has it after the first time. See "A grammar from a pack".
- **To find the regions of a text for the first time, by its indentation:** ahead of time 1.1 times as long in 100,000 lines and 1.6 times in 1000, 0.6 ms and 23 µs more, and on the web 1.3 times in 1000 lines. It also keeps the indentation of each line, which makes each look after an edit 2 to 7000 times as fast. With markers, as in a language that has `#region`, it is 3.6 to 4.1 times ahead of time, 33 ms instead of 9 ms for 100,000 lines, because an expression is asked at each line, see "Regular expressions of the VM". It happens once for a text, and no key waits for all of it: 10,000 lines are read at once, and the others in parts when nothing else is to be done. Only a command that folds right after the opening waits for the rest.
- **To fold one region and unfold it, with few regions in a large text:** 0.3 µs instead of 0.1 ahead of time and 0.9 on the web. With as many regions as the text has it is 0.8 times as long. Nobody can feel it.

Slower than it was in the port, but not than upstream: `getCharCode` takes 161 ns instead of 67 ns for a character among those typed since the last read, because it joins them. Only the part typed last is read as it is. Upstream takes about 1300 ns.
- **To make the HTML of a very long line for a copy, ahead of time:** 0.70 ms instead of 0.53 ms for 20000 characters with a token at every fifth. `StringBuffer` takes longer than `+=` of V8 for each part. Ordinary code, in lines of 40 to 80 characters, takes 0.59 ms instead of 0.62 ms for 20000 characters and 2.04 instead of 2.00 ms for 65536, which is the most that a copy makes without being asked for it. With the hard spaces that only Windows needs it takes 0.67 instead of 0.63 ms and 2.7 instead of 2.0 ms. The smallest of 600 times each, in turns with upstream in Node, on an M1 Pro where others worked.
- **A letter in the view, on macOS, from the key to the picture:** 7.4 ms and not 6.6 with many colors, although the work for its frame is shorter than that of VS Code since text comes from an atlas of glyphs, see "Text from an atlas of glyphs". Before, that work was 1.2 to 2.2 times as much. What takes the rest was not measured.

## Open

For a round at the end of stage 3, on a text model with real tokens and brackets. The tables have the numbers. What is behind by more than 5% comes first here if a user waits for it.

- **The zones between the lines have not been measured with real pictures.** The machine for that was not free. Open are, compiled and in a window, beside the version without widgets in zones: a letter and the wheel in an editor without a zone; the wheel with 3 zones in view that have a widget, of 60 and of 1000; and with 1000 kept widgets that were all shown once. What is known without a window is under "Zones between the lines".
- **The widgets beside VS Code in a window on Windows are not measured again** since text comes from an atlas of glyphs. Before it a letter was clearly behind there, 21.6 ms and not 9.7 from the key to the picture with dense lines, see "Widgets beside VS Code, in a window". In the editor alone it is ahead now, see "Text from an atlas of glyphs". Not answered is why the app of the widgets drew slower than that of the guides, by 1.5 ms with the wheel.
- **The marks at the scrollbar have not been measured in a window,** see "Marks at the scrollbar". Open is Enter with 1000 and with 10000 marks beside VS Code. The part that finds them is ahead of upstream, compiled.
- **Enter with many signs in the glyph margin has been measured only uncompiled,** and not beside VS Code: 0.4 ms more for a picture with 1000 signs in the file and 4 ms more with 10000, see "Signs in the margin". Open are, compiled and in a window, beside VS Code: Enter with 1000 and with 10000 signs. If it is behind there, the lanes behind the cursor could be moved with their lines and not found again. A letter, and Enter without a sign, are not concerned.
- **7 to 8 MB more after scrolling, in the view,** since there is a picture for each line, in the code file and not with many colors. See "The view of `fonaco`". The pictures are let go with their lines, and nothing grows at rest.
- **The next match of a text, on the VM,** in the piece tree alone, 1.6 to 2.1 times as long as upstream in a large file and up to 3.8 times in 100 lines. Through the text model it takes as long as upstream. What is left has no profile yet. The search uses a `RegExp` also for a plain text of more than one character.
- **An expression in a piece of the text buffer, on the VM:** the rest of the piece is still copied for each search, 37 µs in 10000 lines and 250 µs in 100000. An expression can see where its text ends. Nothing in the editor searches for the next match this way: `TextModel` goes line by line for an expression, or, as upstream, copies the rest of the text for one over several lines.
- **A letter, a pair and Enter in one very long line, on the VM,** take 2.3 to 3.2 times as long in 100000 characters: 2.3 ms for a letter and 179 for Enter. 93% of a letter is one expression of the language, `decreaseIndentPattern`. Enter has no profile there; see its entry for 2000 characters. This waits for the regular expressions of the syntax coloring.
- **To edit one line of 10 million characters, on the VM,** takes as long as before: 2.3 ms for an edit and 2.3 for undo in ASCII, 4.6 and 4.6 with characters of two bytes. The line is read again after each edit, and blocks as for shorter lines would make the first edit take three times as long. Upstream was not measured there. In a line of 100000 characters, undo takes 1.09 times as long as upstream and to delete a character as long. To find a text there and mark the matches takes as long as upstream since many decorations go through the tree in one pass.
- **The tokenization in the background, on the web,** as long as the view package does not set `setTimeout0`. In Chrome the port takes 945 to 1052 ms for 100000 lines with nested timers, and 161 to 168 ms with a message to a `MessageChannel` in their place: about 140 steps, each of which waits for 5 ms. Upstream posts a message too, but was not measured in Chrome. Measured on 2026-12-24 with other work on the machine, 4 runs of each in turn.
- **Opening a small file, on the web,** takes 1.1 times as long, see "Whole actions". A large file opens as fast as in upstream or faster. What a user would gain most from is a tree that is only built as far as the view needs it: all of the first tree of 100000 lines is built for the first 50. It was not tried. A bracket is red if its partner is missing, so that such a tree has to go on until the pairs of the view are closed, and edits have to meet a tree without an end.
- **To replace a few decorations among many others,** 1.2 to 1.4 times as long on the VM and 1.1 to 1.2 times on the web. To fill the interval tree one by one takes 1.2 to 1.3 times as long on both sides, and this is a part of it. Many at once go through the tree in one pass, see "Decorations". To find a text and mark its 10 matches in 100 lines takes 1.7 times as long on the VM and 1.3 on the web, 3 and 1 µs more. In 100000 lines, with 10000 matches, it takes 0.8 to 1.0 times as long on the VM and 0.6 on the web, see "The marks of the find box".
- **A search with many matches, on the VM:** each match costs a call of the regular expression, 0.35 to 0.5 µs, however plain the text is, while the text between the matches costs 0.15 ns for each character. In the profile of "find a text and mark the matches" these calls are 36 to 40% of the whole time. Two searches in Dart were tried in a small program on 2026-12-25, with 100 and 10000 lines, and left. One that skips ahead by the length of the word took 0.53 to 0.62 times as long for "compute", which is in each tenth line, but 4 to 8 times for a word that is not there, and 1.8 to 7 times on the web. `String.indexOf` took 1.8 to 4.6 times as long for "compute" and up to 63 times for a word that is not there. A single character is found without the expression, see [model.md](model.md), "Search"; its places take 0.6 to 0.9 times as long as upstream. No profile of the rest yet.
- **To find the places of a letter, on the web:** 0.6 times as long as upstream in 100000 lines, but 1.1 times in 100 lines, 2 µs more, and 1.7 times in a line of 100000 characters, 0.16 ms more. In the profile of the long line no single part stands out: `indexOf` takes 17% of the time, the loop over the forms with the calls around it 25%, garbage 12%, and the rest goes into the ranges and the matches.
- **To replace many matches and undo it, on the web:** 1.04 to 1.08 times as long as upstream with 10000 matches in 100000 lines and 1.16 with Vietnamese. It was 1.92 and 1.94 before the texts of an undo step were read with less work, and 1.16 and 1.48 before a change counted its line endings once. In the profile from before that last step, 36% go into bringing the tree of the brackets up to date, as in upstream, 14% into garbage, and up to 12% into writing and reading the texts of the undo step.
- **The last element of the undo stack, on the VM,** takes 2 times as long, 11 ns, see "Undo".
- **The chain of deriveds, on the web,** 1.1 times as long. What is left are the iterators over the observers, mostly over a single one. `LiveSet.only` in their place would be wrong: an observer that is added during the loop has to hear of the change as well. First measure what could be gained at most.
- **What a view of 50 lines asks for, on the VM** (`view_lines`, one run on 2026-12-25). Its decorations take 1.4 times as long as upstream after a scroll with 50 of them, 2.3 µs in total, and 1.8 times with 1000, 47 µs. After an edit it is 1.3 times on both platforms. Most of it is one look into the map of the places in the view for each decoration. The segments of a line with 200 decorations take 1.9 times as long, 87 µs, and with 8 less than upstream. 1000 zones of the overview ruler in another height take 1.6 times as long on the VM and 1.4 on the web, 53 and 43 µs for each step of a resize, if they come in the order of the lines (measured on 2026-12-26). In no order, as in `view_lines`, they take 5 to 6 times as long, 190 and 175 µs: the port sorts the zones by their color only and expects the order from who makes them, so that it then has to sort their places each time. The decorations of 3 injected texts take 1.7 times as long on the web, 40 ns more for each such line. No profile yet of the last three: the segments, the zones and the injected texts.
- **To wrap lines whose characters are not all of one width,** such as Chinese, or with tabs inside. Chinese takes 0.91 times as long as what VS Code runs on the VM and 1.18 times on the web, lines with tabs inside 1.06 and 1.19 times. The second algorithm of upstream, which VS Code never runs (see [view_model.md](view_model.md)), needs only a quarter to a seventh of the time there. Idea for a change of the width: take the old breaks as a guess and check it, so that the result stays that of a fresh computation.
- **To match a bracket, on the web:** 1.2 to 1.4 times as long, 0.3 to 0.4 µs. On the VM it takes 0.7 to 1.0 times as long. No profile yet.
- **To guess the indentation of a text with very long lines, on the VM,** when it is opened: 5.6 ms more for 100 lines of 115000 characters, 27.7 instead of 22.1 ms. Upstream takes 28.5 ms with and without the guess, the port on the web 35.0 and 34.3. No profile yet; probably it is the copy of each line, see [model.md](model.md), of which only the first characters are needed. For 100000 short lines the guess takes 0.5 ms. Measured on 2026-12-28 on the Apple M1 Pro with a load of 60 to 75, so roughly: with and without the guess in turn in one program, the smallest value of two runs of 4 s.
- **The guides of the indentation:** 1.2 to 1.5 times as long. On the VM each line is copied to read its first characters, see [model.md](model.md). It needs a new member of the text buffer. Not looked at on the web.
- **Brackets in a text of more than 5 million characters,** which has no tree: 3 to 5 times as long on the VM. For the brackets around a position it is 5 times on the web too, 4 µs for each question. The search uses the regular expressions of `RichEditBrackets`.
- **To select columns:** 1.11 times as long on the VM and 1.09 on the web, 0.1 µs for a line. No profile yet.
- **The automatic indentation, on the VM:** a bracket that is typed takes 1.1 times as long as upstream and the good indentation of a line 1.4, that is 2 to 7 µs more for a key; Enter takes 0.8 in short lines. To look for white space at the end of a line takes 1.5 times as long (47 and 31 ns). On the web the port needs 0.14 to 0.21 of the time for the first three, and as long as upstream for the last. To indent and outdent a line takes 1.1 times as long on both. The regular expressions of the language are the likely reason, see above, but there is no profile yet. `indentation`, 3 runs, load 4.7. Typing as a whole is faster than upstream in short lines, see "Typing", and for Enter in long ones the next entry.
- **Enter in a long line, on the VM,** with rules as those of TypeScript: 2.5 times as long as upstream with 2000 characters, 216 instead of 88 µs for each key of the row. To type a letter or a bracket there is not slower. The reason is the expressions of the language, which the port cannot change: on such a line `increaseIndentPattern` takes 168 µs (V8: 11), `indentNextLinePattern` 280 (23) and `decreaseIndentPattern` 44 (7). They run on the line of the cursor, and the second one again for the line above. That is about 0.77 of the 0.86 ms that one round of the row takes. It took 3.2 times as long before the line above was asked only for what counts. On the web Enter takes 0.42 times as long. To keep the results for a line does not help: no rule is asked twice about the same text for one Enter, and the next Enter has a line with another text. Only the benchmark, which presses Enter in the same line again, would look better.
- **To type a bracket in a large file, on the web:** as fast as upstream, 0.98 times as long with the other rows and 1.03 to 1.06 times alone. In a profile 43% of the time go into bringing the tree of the brackets up to date, upstream 30%. To join its parts without casts gained only 1% and was taken back.
- **To delete a character with one cursor, on the web:** 0.97 to 1.05 times as long as upstream with the other rows, and 1.2 to 1.3 times alone. It was 1.24 to 1.29 and 1.36 to 1.48. It does not grow with the file, and with 1000 cursors it takes 0.78 times as long. In the profile 0.6 of 6.9 µs go into the hash table with the ids of the decorations: each key tracks the selection under a new id, as upstream. With all that the view reads it takes 1.06 times as long, in 100 lines and in 100000. It was 1.4 before the questions about brackets needed less work.
- **From the text to the view and back:** 0.8 to 1.4 times as long as upstream on the VM and 1.3 to 1.7 times on the web, up to 105 ns more for a place there and back. `validatePosition` was about half of the time on the web; since it goes through the tree of the text once for each line, not twice, a place takes 28 to 45% less on the VM and 23 to 33% less on the web. What is left has no new profile. `validatePosition` alone, in ns on the VM and on the web, before and after, in a small program: 49 → 15 and 45 → 18 for a line in one piece, 43 → 23 and 44 → 29 for the last line, 72 → 37 and 72 → 40 for a line with one edit, 135 → 98 and 147 → 85 with 10 edits, 718 → 741 and 679 → 536 with 200.
- **The data of a line in the view, on the VM:** 1.6 to 1.9 times as long, 50 to 75 ns more for a line, and 2.2 times with Vietnamese, 110 ns more. The VM copies each text that is cut out of another, V8 only refers to the old one until it is read. To cut out 50 characters takes 32 ns, and 66 ns where a character has two bytes, because that is a call into the runtime. On the web the port takes 0.9 to 1.0 times as long.
- **The decorations of 50 lines in the view, on the web:** after an edit up to 1.08 times as long as upstream with no decoration in them, 0.06 µs more. A scroll by 45 lines takes 1.1 times as long with two decorations in each line, 1 µs more, and as long as upstream with 20.
- **To fold and unfold many regions at once** in 100000 lines: 1.3 to 1.6 times as long on the VM and 1.1 to 1.3 on the web, up to 2 ms more for 2000 regions, there and back. One region in 100 wrapped lines takes twice as long on the VM, 1.9 µs more. **To set the same regions again:** 1.3 to 1.5 times on the VM and up to 1.2 on the web, up to 63 µs more with 2000 regions, after a pause that follows an edit of whole lines. Without a profile on the VM yet. To fold and unfold many stays as it is: it is rare, and in the whole view model, where the user meets it, it takes 0.9 to 1.05 times as long as in upstream with 100000 lines.
- **What the whole view model does,** see its table. *A scroll by one line* takes 1.5 to 2.2 times as long on the VM and 1.2 to 1.4 on the web, up to 2.2 µs more for each picture. On the VM 2.5 to 2.9 µs are one timer: after a pause the tokens of the lines that can be seen are looked at again, and each scroll starts this pause anew. A pause that only notes the time when it begins again, and waits for the rest when its timer ends, was tried on 2026-12-26 and taken back. In the row no timer ever ends, so that it cannot show the price: with an event loop the timer really ends every 50 ms and wakes the program, which costs more than the timers that are saved. For one pause that begins again every 8, 16 and 33 ms, the whole process took 0.47, 1.2 and 3.1 times as many cycles as with a new timer each time, and 0.43, 0.9 and 1.8 times as many instructions (medians of 5 runs of 10 s, less what the same program takes without a pause). Within a step it saved 9 to 16 µs, 0.1% of a picture. So this stays behind upstream. *To set the same regions again* takes 15 to 30 times as long, up to 0.23 ms more on the VM and 0.35 on the web with 2000 regions: upstream looks only whether the regions are the same and not whether the lines agree. It happens after a pause that follows an edit of whole lines, and not for each key. *On the web* a letter and its undo take 1.1 to 1.3 times as long, up to 4.3 µs more, and to move a cursor 1.4 to 1.6 times, 0.5 µs more. Their profiles from 2026-12-26 show no single cause any more: by itself no method takes more than 4% of a letter, 7% of a move and 9% of a scroll. A scroll far away takes 1.2 to 1.4 times as long there, up to 8 µs more, and up to 1.2 on the VM. To fold in 100 lines takes 1.7 times, 4 µs more, and to fold many 1.4 times, 5 µs more. No profile yet of the folds on the web.
- **To draw a line without HTML, on the VM,** 1.1 times as long as upstream with its HTML, in Vietnamese and Chinese 1.3 to 1.4 times: up to 54 µs more for a whole view, and 1.7 ms more for one with lines of 10000 characters, which takes 14 in upstream. On the web it is faster in all rows. See "What a line draws".
- **To draw very long lines as HTML, on the web,** 2.6 times as long: 37 ms for 50 lines of 10000 characters, where a third is for the parts. Shorter lines take 0.8 to 1.2 times as long. It has no profile yet. It concerns the view for the web, which comes later. On the VM the HTML takes up to 2.2 times as long, but no view draws HTML there.
- **To match a path with a pattern such as `**/src/*/l*.dart`, on the web:** 1.5 to 1.6 times as long as the regular expression of upstream, 0.1 µs more. Two forms of the table of states took the same time. A registry asks once for a text and keeps the answer, so that nobody waits for it.

Not about the speed of the port: a fault in a red-black tree often makes a circle or a loop without an end, and `mutate.dart` then waits for its limit. For `rb_tree_base.dart` these are 64 of 122 faults. A check of the invariants of the tree, turned on in the tests, would find them at once. Upstream has `assertTreeInvariants`.
- **The diff of one very long line, on the web:** 1.5 times as long as the wasm, 0.8 ms instead of 0.5 for 13000 characters with 40 changed words. Upstream's own `advanced` takes 7 ms. No profile yet.
- **A diff in which much has changed, on the web:** 1.08 times as long as the wasm with 300 lines that are all different, and as long with 20% of 1000 or 10000 lines changed. Ahead of time it takes 0.88 to 0.95 times as long.
- **A file in which only the indentation changed, on the web:** the default diff takes 1.5 times as long as the wasm, 84 ms instead of 56 for 5000 lines, and ahead of time 1.2 times. Upstream's own `advanced` takes 183 ms. `legacy` takes 1.14 times as long as upstream there, 2 ms, and 1.21 times for one line of 13000 characters.
- **`LcsDiff` with sequences that have little in common, on the web:** 1.2 times as long as upstream, 92 ms instead of 75 for 4000 characters of which each one was a candidate for a change. `legacy` gets there with some thousand lines that are all different. In a second measurement on another Mac it took 0.95 times as long. In all other rows it is faster.

## Memory

`dart run parity/bin/memory.dart` opens a file in upstream and in the port, does the same work in both, and prints the megabytes in use after a full collection, without those from before. Each file has a process of its own. It takes about a minute.

- **It depends little on the load of the machine.** Two runs differed by at most 1% in the files from 100000 lines on, and by up to 0.04 MB in the small ones.
- **The VM is asked in a program that is not compiled ahead of time,** because only such a one answers. The process of one that is compiled ahead of time grew by 26 and 31 MB for each further model of 100000 lines with its tokens, and with the JIT by 27 and 29 MB, so that the objects take the same room in both.
- **Above 5 million characters a model has no colors for its brackets,** in upstream too. The file of 10 MB is without them.
- **The numbers have to be printed at the end,** as for the table below. Node makes its output stream with the first line that it prints, 0.23 MB in upstream and 0.64 on the web. When each row was printed at once, this counted as memory of the file, and small files seemed to take more on the web than in upstream.
- It does not cover the view, the memory for graphics and what runs while nothing happens.

On 2026-12-26, Apple M1 Pro, Dart 3.14.3 and Node 26.5, in MB:

| | Upstream, Node | Port, VM | Port, web | VM | Web |
|---|---:|---:|---:|---:|---:|
| 100 files of 1 line: all lines have tokens | 2.41 | 1.17 | 1.79 | 0.49 | 0.74 |
| 100 files of 1 line: after typing | 4.03 | 2.57 | 3.67 | 0.64 | 0.91 |
| 10 files of 100 lines: all lines have tokens | 1.12 | 0.54 | 0.89 | 0.48 | 0.79 |
| 10 files of 100 lines: after typing | 2.02 | 1.14 | 1.60 | 0.57 | 0.79 |
| 1000 lines: all lines have tokens | 0.58 | 0.32 | 0.45 | 0.55 | 0.77 |
| 1000 lines: after typing | 1.11 | 0.90 | 0.98 | 0.81 | 0.89 |
| 100000 lines, 3 MB: opened, with the start shown | 27.3 | 17.4 | 21.8 | 0.64 | 0.80 |
| 100000 lines, 3 MB: all lines have tokens | 44.9 | 27.3 | 31.5 | 0.61 | 0.70 |
| 100000 lines, 3 MB: decorations | 47.8 | 30.1 | 34.5 | 0.63 | 0.72 |
| 100000 lines, 3 MB: after typing | 49.5 | 32.0 | 36.6 | 0.65 | 0.74 |
| 100000 lines with Vietnamese: all lines have tokens | 47.6 | 30.0 | 34.2 | 0.63 | 0.72 |
| 250000 lines, 10 MB: opened, with the start shown | 11.0 | 11.0 | 11.1 | 1.00 | 1.01 |
| 250000 lines, 10 MB: all lines have tokens | 54.6 | 34.6 | 34.8 | 0.63 | 0.64 |
| 250000 lines, 10 MB: after typing | 57.8 | 39.1 | 39.4 | 0.68 | 0.68 |

**Why the port took more on the web until then.** With all tokens it took 54.9 MB for 100000 lines, 1.22 times as much as upstream, and 83.1 MB for the file of 10 MB, 1.52 times. Each line had a `Uint32List` with its tokens. V8 takes 104 bytes for such a list and 96 for the buffer behind it, also when the numbers need less than that; upstream keeps only the buffer. Now the tokens of all lines are in blocks, see [tokens.md](tokens.md). The tokens alone of 100000 lines, in MB, counted in snapshots of the heap and with the brackets left out:

| | Upstream, Node | Port, VM | Port, web |
|---|---:|---:|---:|
| a list for each line | 17.7 | 13.0 | 29.2 |
| only a buffer for each line, as upstream | 17.7 | 14.6 | 19.2 |
| blocks for all lines | 17.7 | 9.9 | 10.1 |

The brackets alone took 23.9 MB in upstream, 16.4 on the VM and 19.6 on the web, before their nodes got lighter.

**A list node of the brackets** takes 80 bytes on the web, as in upstream, and 64 on the VM, 88 and 80 before. A file of 100000 lines has 140000 of them, so that it takes 1.1 MB less on the web and 2.2 on the VM when it is opened. A list that must not change has a class of its own, as in upstream, in place of a field in each. Do not put this mark and the height into one number instead: the bytes are the same, but on the VM "parse after typing" then took 11 to 13% longer.

The two classes save more on the web once all lines have tokens, 2.1 MB with 100000 lines. The length of a node is a number from 2^31 on when it has 32 lines or more. Once V8 has seen one in a class, it keeps the length of each new node of the class as an object of 16 bytes. With a single class all 139991 list nodes had such an object. Now about 9100 have one, and in upstream about 9400: probably because the first tree has the nodes that must not change, so that the class of the others has not seen a long one when most of them are made. This holds for the first large file. With two of them open, 144920 of 279852 nodes have the object, in the port and in upstream.

**A step of undo** takes 104 bytes less on the web. With what the edit leaves in the text that is 799 and not 903 for a word of four letters, 10000 of them in 1000 lines. A closed step keeps the buffer of its bytes, as upstream, and not the `Uint8Array` beside it. On the VM a `Uint8List` has its bytes inside.

Both together, in times of upstream, 5 runs before and after in turn on an Apple M1, those of `bracket_pairs` 9:

| | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|
| 100 lines: parse after typing | 0.82 | 0.83 | 0.87 | 0.86 |
| 10000 lines: parse after typing | 0.77 | 0.78 | 0.90 | 0.95 |
| 100000 lines: open and show the start | 0.73 | 0.73 | 0.90 | 0.92 |
| 100000 lines: get all tokens and the brackets | 0.92 | 0.92 | 0.99 | 0.99 |
| 100000 lines: type a letter | 0.34 | 0.34 | 0.62 | 0.62 |
| 100000 lines: Enter and a letter | 0.13 | 0.13 | 0.21 | 0.21 |
| 100000 lines: delete a character | 0.43 | 0.43 | 0.84 | 0.85 |
| 100000 lines: undo and redo a step | 0.19 | 0.19 | 0.38 | 0.39 |

On the web to delete a character takes 45.5 µs before and 46.0 after, and a step of undo 45.1 and 45.9. The runs do not overlap, so that this is no noise: 1 to 2% for less memory, which nobody feels. Which part comes from the nodes and which from the step of undo was not measured. To open the file takes 58.6 ms before and 59.9 after on the web; there the runs overlap. The runs of "10000 lines: parse after typing" there lie from 6.0 to 6.6 µs on both sides.

**A decoration** takes 293 bytes on the web, 514 before, and 281 on the VM, 314 before. Upstream takes 292 or 366: V8 keeps five numbers of a node as objects of their own in some runs, and in others none. On the VM only the fields of the node count, about 32 bytes at 11 sizes from 300 to 200000. On the web these were three things, counted for 10000 decorations in snapshots of the heap:

- *The numbers, 1.1 MB.* `Length.columnCount` was a difference of two numbers from 2^31 on, see "What is known of the platforms". Its result made V8 keep two fields of each `Range` as objects, and from them five of each node of the interval tree.
- *The fields of the node, 0.5 MB.* An object of a class of Dart has room for 10 fields in V8, whatever their order. The node had 21, and 11 were in a second object of 112 bytes. Now it has 16, and that object takes 64: what the options of the decoration say is read there.
- *The map of the ids, 0.6 MB.* `HashMap` in place of `LinkedHashMap`, which has an entry of 56 bytes for each key. The VM keeps the map that it had. `HashMap` takes more there at most sizes, 69 bytes for each key and not 31 with 200000, and with it a decoration was heavier than before at 7 of the 10 sizes from 1000 on. At 10000, the size of the table, it was not.

The node still takes 168 bytes on the web, and the one of upstream 144. Color and flags in the bits of one number, as upstream has them, would save no more here, and to replace all decorations took 4 to 7% longer on the VM.

Other shapes of files, the tokens and what comes with them, in KB, before and after the blocks:

| | Upstream, Node | Port, VM | Port, web |
|---|---:|---:|---:|
| 100 empty files | 1642 | 1135 → 957 | 1357 → 1148 |
| 100 files of 10 lines | 1909 | 1347 → 1141 | 1639 → 1378 |
| 100 files of 100 lines | 3760 | 2680 → 2269 | 4319 → 2670 |
| 100000 lines with only the default token | 11317 | 4804 → 553 | 23925 → 567 |
| 100000 lines with 10 tokens | 18518 | 12804 → 9020 | 29502 → 9042 |
| 10 lines with 20000 tokens each | 1601 | 1603 → 1601 | 1605 → 1603 |

## Measurements

2026-12-25, `506afdf`, Apple M1 Pro with 8 cores and 32 GB, macOS, 3 runs in turn, load 2.2 to 3.2, unless a table says otherwise. The load is the average of one minute. Nanoseconds for each operation; the last two columns are the port divided by upstream. All tables are from one session, one benchmark after the other, but for "Whole actions", "Brackets", "Brackets and guides of a text model" and "Cursors": they were measured again on the same day; the last two say when. "Brackets" is from after the work on the first tree of brackets, load 2.4 to 5.2. Before it, to open 100000 lines took 1.33 times as long as upstream ahead of time and 1.53 times on the web, and to get all its tokens and brackets 1.20 and 1.23. "Whole actions" was measured once more on that day, with `1c8368d` for "before" and with the walk through the tree of brackets that needs less work, load 2.5 to 7.0.

The runs of a row differ mostly by less than 5%, in single rows by up to 17% for upstream, 13% ahead of time and 20% on the web. More than that: in upstream up to 34% in the rows of `user_actions` with 100000 lines that type or show a page, and in 100000 lines of `brackets_and_guides` 83% for "type and delete a character" and 43% for "type, delete and read the brackets". On the web 34% in "down and up" with one cursor.

### Whole actions

`user_actions`: what a user does, from the key to all that a view of 50 lines reads afterwards. That are the tokens and the text of the line, or of all lines for a new page, the decorations with the colors of the brackets, the partner of the bracket at the cursor and the guides of the indentation. The painting is not part of it. A block of ten lines has four levels of brackets, comments and texts. The rows that type, paste, delete and replace take everything back at the end and show the text again. Opening starts from the text in chunks, and needs the tokens of the first page only; the tree of the brackets then comes from the whole text without tokens. "Get all tokens" has the time of the tokenizer of the benchmark in it.

In a line of 100000 characters the tokenizer gives a single token, as VS Code does from 20000 on, so that it has no brackets to show. Of a line of 1000000 characters there is no row: in upstream Enter in it did not end within a minute, and the port was not tried.

The times are divided by those of upstream. "Before" is the state in which each question about brackets had a hash table and casts.

| | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: open and show the start | 122914.9 | 0.90 | 0.86 | 1.27 | 1.13 |
| 100 lines: get all tokens and the brackets | 136166.7 | 0.98 | 0.96 | 1.25 | 1.15 |
| 100 lines: type a letter | 52955.9 | 0.57 | 0.50 | 1.28 | 0.97 |
| 100 lines: type a pair | 73934.6 | 0.53 | 0.46 | 1.33 | 1.02 |
| 100 lines: Enter and a letter | 75780.0 | 0.56 | 0.50 | 1.10 | 0.85 |
| 100 lines: delete a character | 41283.0 | 0.57 | 0.48 | 1.44 | 1.07 |
| 100 lines: undo and redo a step | 41434.6 | 0.56 | 0.48 | 1.39 | 1.02 |
| 100 lines: paste 100 lines and undo | 843177.4 | 0.22 | 0.20 | 0.34 | 0.30 |
| 100 lines: delete 50 lines and undo | 639682.0 | 0.17 | 0.16 | 0.30 | 0.26 |
| 100 lines: show another page | 28356.1 | 0.65 | 0.54 | 1.47 | 0.94 |
| 100 lines: find the next match | 1447.0 | 0.82 | 0.83 | 0.78 | 0.78 |
| 100 lines: find a text and mark the matches | 4557.0 | 2.48 | 2.47 | 1.95 | 1.95 |
| 100 lines: type a letter beside marked matches | 53226.4 | 0.58 | 0.51 | 1.29 | 1.00 |
| 100 lines: replace all matches and undo | 319257.2 | 0.48 | 0.46 | 0.90 | 0.81 |
| 100000 lines: open and show the start | 59979208.0 | 0.80 | 0.80 | 1.02 | 1.03 |
| 100000 lines: get all tokens and the brackets | 150445667.0 | 0.92 | 0.92 | 1.06 | 1.05 |
| 100000 lines: type a letter | 63227.1 | 0.53 | 0.48 | 1.21 | 0.93 |
| 100000 lines: type a pair | 85909.8 | 0.53 | 0.47 | 1.27 | 1.00 |
| 100000 lines: Enter and a letter | 323548.6 | 0.15 | 0.13 | 0.28 | 0.22 |
| 100000 lines: delete a character | 48706.0 | 0.57 | 0.49 | 1.38 | 1.06 |
| 100000 lines: undo and redo a step | 117399.6 | 0.23 | 0.20 | 0.55 | 0.42 |
| 100000 lines: paste 100 lines and undo | 1139891.7 | 0.17 | 0.16 | 0.27 | 0.25 |
| 100000 lines: paste 10000 lines and undo | 19770875.0 | 0.71 | 0.71 | 0.95 | 0.94 |
| 100000 lines: delete 50 lines and undo | 692836.2 | 0.17 | 0.16 | 0.32 | 0.28 |
| 100000 lines: show another page | 41683.5 | 0.50 | 0.42 | 1.18 | 0.80 |
| 100000 lines: find the next match | 1710.0 | 0.80 | 0.80 | 0.76 | 0.76 |
| 100000 lines: find a text and mark the matches | 9078500.0 | 1.27 | 1.27 | 1.12 | 1.12 |
| 100000 lines: type a letter beside marked matches | 66046.4 | 0.53 | 0.48 | 1.17 | 0.93 |
| 100000 lines: replace all matches and undo | 314817708.0 | 0.78 | 0.78 | 1.04 | 1.04 |
| 100000 lines with Vietnamese: open and show the start | 65561583.0 | 0.90 | 0.90 | 1.05 | 1.06 |
| 100000 lines with Vietnamese: get all tokens and the brackets | 151307292.0 | 0.97 | 0.96 | 1.04 | 1.04 |
| 100000 lines with Vietnamese: type a letter | 63638.8 | 0.58 | 0.53 | 1.18 | 0.92 |
| 100000 lines with Vietnamese: type a pair | 86500.7 | 0.58 | 0.52 | 1.25 | 0.99 |
| 100000 lines with Vietnamese: Enter and a letter | 205658.0 | 0.25 | 0.23 | 0.44 | 0.36 |
| 100000 lines with Vietnamese: delete a character | 48760.4 | 0.63 | 0.55 | 1.37 | 1.06 |
| 100000 lines with Vietnamese: undo and redo a step | 81592.5 | 0.37 | 0.32 | 0.79 | 0.61 |
| 100000 lines with Vietnamese: paste 100 lines and undo | 943184.2 | 0.21 | 0.20 | 0.34 | 0.30 |
| 100000 lines with Vietnamese: paste 10000 lines and undo | 19224625.0 | 0.73 | 0.74 | 0.96 | 0.97 |
| 100000 lines with Vietnamese: delete 50 lines and undo | 915155.5 | 0.15 | 0.14 | 0.25 | 0.22 |
| 100000 lines with Vietnamese: show another page | 42110.4 | 0.61 | 0.53 | 1.16 | 0.80 |
| 100000 lines with Vietnamese: find the next match | 1745.2 | 0.70 | 0.69 | 0.75 | 0.75 |
| 100000 lines with Vietnamese: find a text and mark the matches | 8967864.5 | 1.14 | 1.12 | 1.18 | 1.17 |
| 100000 lines with Vietnamese: type a letter beside marked matches | 65938.0 | 0.58 | 0.53 | 1.19 | 0.94 |
| 100000 lines with Vietnamese: replace all matches and undo | 307595125.0 | 0.93 | 0.91 | 1.19 | 1.16 |
| a line of 100000 characters: open and show the start | 261580.2 | 0.73 | 0.74 | 1.18 | 1.20 |
| a line of 100000 characters: get all tokens and the brackets | 1411.7 | 1.13 | 1.14 | 2.17 | 2.28 |
| a line of 100000 characters: type a letter | 849614.6 | 2.75 | 2.74 | 0.49 | 0.50 |
| a line of 100000 characters: type a pair | 801925.4 | 2.96 | 3.20 | 0.51 | 0.53 |
| a line of 100000 characters: Enter and a letter | 75992708.2 | 2.38 | 2.35 | 0.50 | 0.51 |
| a line of 100000 characters: delete a character | 13787.0 | 3.11 | 1.00 | 1.23 | 1.22 |
| a line of 100000 characters: undo and redo a step | 18612.0 | 3.87 | 1.09 | 0.78 | 0.78 |
| a line of 100000 characters: find the next match | 658.5 | 30.71 | 1.14 | 1.23 | 1.25 |
| a line of 100000 characters: find a text and mark the matches | 571117.0 | 1.91 | 1.92 | 1.46 | 1.48 |
| a line of 100000 characters: type a letter beside marked matches | 1006559.9 | 2.56 | 2.53 | 0.75 | 0.79 |
| a line of 100000 characters: replace all matches and undo | 3503699.0 | 0.55 | 0.56 | 1.07 | 1.08 |

A find box searches for a single letter after the first key. Measured on 2026-12-25 on another machine, Apple M1, 8 cores, 16 GB, 5 runs in turn, load 2.0 to 2.3. "Before" is `e1aaeef`, where the regular expression searched on the VM too. All places of "e" without regard to case, at most 19999:

| | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: find the places of a letter | 14071.8 | 4.69 | 1.41 | 2.33 | 2.32 |
| 100000 lines: find the places of a letter | 3331833.3 | 3.23 | 1.23 | 1.57 | 1.58 |
| 100000 lines with Vietnamese: find the places of a letter | 3908942.7 | 4.13 | 1.26 | 1.51 | 1.51 |
| a line of 100000 characters: find the places of a letter | 224601.1 | 10.16 | 2.01 | 3.17 | 3.13 |

In the same run, "find a text and mark the matches" took 0 to 2% longer on the VM than before. A first version, in which one method gave the matches of both ways, took 2 to 4% longer. The next match takes as long as before.

Since 2026-12-26 the web searches with `indexOf` for each form of the letter, and both give the matches without a generator, without a copy of the list, and with a small class for the match of a letter. The line of a match is searched for from that of the match before. 3 runs in turn on that day, load 3 to 7:

| | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: find the places of a letter | 15867.1 | 1.30 | 0.62 | 2.10 | 1.13 |
| 100000 lines: find the places of a letter | 3795723.9 | 1.14 | 0.58 | 1.40 | 0.57 |
| 100000 lines with Vietnamese: find the places of a letter | 4075536.5 | 1.24 | 0.71 | 1.42 | 0.58 |
| a line of 100000 characters: find the places of a letter | 230388.9 | 1.97 | 0.86 | 3.17 | 1.68 |

In the same run the next match took 0 to 12% less than before, and "find a text and mark the matches" 5 to 28% less.

The first search in a text looks at the next 1024 characters before it looks for each form in the rest. Without that, the next match of a letter whose capital is missing took 17 µs in a chunk of 64 KB, and with it 0.8, where the expression takes 0.6. This look is a method of its own: as part of `firstIndexIn` it made the places of a letter take 1.2 to 1.3 times as long.

In a small program on the web, a letter that is not in 10000 lines takes 0.09 to 0.25 times as long as with the expression if it is searched for without regard to case, and as long with regard to it. A letter of Vietnamese takes 1.8 to 2.5 times as long in a text without characters of two bytes, 1.1 to 1.5 µs instead of 0.6 for the whole search. The loop of the VM took up to 86 times as long there. The first form of `FirstOfCharacters` went through a list with `indexed` and `min` and marked a missing character with the largest whole number: with that, the letters of the first table took 1.1 to 1.3 times as long as with the expression.

In a small program on the machine of 2026-12-25, a letter of Vietnamese that is in each line of 10000 takes 0.12 times as long as with the expression, and one that is not in the text as long as with it.

The rows of the line of 100000 characters in the first table were measured again on 2026-12-25, 3 runs in turn, load 6 to 7, against upstream in the same run. "Before" is `cfec813` there. Since then a search for a text copies parts of 512 characters and more, not the rest of the line, and a line that was edited is joined from blocks. In usual files the next match takes as long as before, 0.65 to 0.81 times as long as upstream; with 1024 characters for the first part it took 0.65 to 0.96 times.

An edit in a file of 10 MB, in a small program without a view: the time until the new line was read, and the most memory of the process. Median of 3 runs, before and after the blocks:

| | First edit, µs | Later edits | Undo | Memory, MB |
|---|---:|---:|---:|---:|
| 100 lines of 100000 characters, ASCII | 91 → 97 | 48 → 8 | 49 → 14 | 39 → 40 |
| the same with characters of two bytes | 62 → 75 | 29 → 23 | 17 → 11 | 57 → 57 |
| one line, ASCII | 3169 → 2957 | 2348 → 2336 | 2275 → 2275 | 70 → 71 |
| the same with characters of two bytes | 4912 → 4728 | 4634 → 4627 | 4605 → 4689 | 122 → 124 |

The first edit in a long line takes 6 to 13 µs longer, because the blocks are cut then; the edits after it earn that back. One line of 10 million characters, edited in the middle, has no blocks, so that its differences are those from run to run. Only parts of at most 524288 characters get some, such as the start of the line before an edit near it.

To read a short line of several pieces takes 3 to 4% longer with the blocks, about 12 ns, in 100 lines with many edits; in 100000 lines the difference is at most 3%. To look at the length before the call to the blocks gained at most 1% and was taken back.

The limit of the blocks holds for all lines together. Several cursors, each in its own line of 100000 characters, that type 30 letters and undo them, in the same kind of program, µs for each line and step, two runs:

| | Before: type | Now: type | Before: undo | Now: undo |
|---|---:|---:|---:|---:|
| 10 cursors, ASCII | 48 to 51 | 10 to 11 | 46 to 51 | 10 |
| 20 cursors, ASCII | 47 to 50 | 53 to 54 | 47 to 50 | 53 to 54 |
| 50 cursors, ASCII | 46 to 49 | 55 to 57 | 47 to 51 | 54 to 56 |
| 10 cursors, characters of two bytes | 22 to 26 | 15 to 16 | 24 to 27 | 15 to 17 |
| 20 cursors, characters of two bytes | 22 to 24 | 31 to 32 | 22 | 31 |
| 50 cursors, characters of two bytes | 27 | 33 to 34 | 24 to 26 | 32 to 33 |

From 11 such lines on, each round throws out the blocks that the next one needs, and a line takes 3 to 10 µs longer than without blocks. That is left as it is: a higher limit only moves the border and keeps more text, and to make no new blocks at the limit would leave a line that is edited later without any. The highest memory of the process rose from 66 to 82 MB in ASCII and from 86 to 112 with characters of two bytes, more than the blocks themselves, which hold at most one million characters. 50 cursors in lines of 20000 characters stay below the limit: 13 µs before, 7 now, and 36 MB before, 69 now.

Only the blocks are held longer; the rest is garbage, for which the VM lets its heap grow. The heap after a full collection, in MB, before and after the blocks, when 30 letters were typed and undone again and again:

| | Opened | 60 steps | 600 steps | 3000 steps | A new text |
|---|---:|---:|---:|---:|---:|
| VM, 50 cursors in lines of 20000 characters, ASCII | 20.8 → 20.9 | 22.8 → 23.8 | 23.2 → 24.2 | 23.3 → 24.3 | 21.2 → 21.3 |
| VM, 20 cursors in lines of 100000 characters, ASCII | 31.4 → 31.7 | 31.5 → 32.0 | 31.6 → 32.4 | 31.7 → 32.4 | 21.5 → 21.6 |
| VM, one line of 1000000 characters, ASCII | 23.4 → 23.5 | 24.4 → 25.6 | 24.4 → 25.6 | 24.5 → 25.6 | 22.5 → 22.6 |
| the same with characters of two bytes | 25.5 → 25.6 | 27.5 → 29.6 | 27.5 → 29.6 | 27.5 → 29.7 | 23.5 → 23.7 |
| Node, one line of 1000000 characters, ASCII | 7.8 → 7.8 | 8.8 → 8.8 | 8.8 → 8.8 | 8.9 → 8.8 | 6.8 → 6.8 |

With dart2js there are no blocks. Where a part of a string is a view of the whole, a block could only hold the text of its own chunk, which the tree holds as well, never the line from before an edit.

### Lines that wrap

`line_breaks`, one run on 2026-12-25, ns for each line, all lines of the file wrapped at 80 and 70 columns in turn. "Old breaks" is the second algorithm of upstream, which starts from the breaks of the other width; VS Code never runs it.

| | Upstream | Upstream, old breaks | Port, VM | Port, web |
|---|---:|---:|---:|---:|
| 100000 lines of code | 657 | 232 | 159 | 210 |
| 100 lines of code | 664 | 230 | 116 | 184 |
| 10000 lines in Vietnamese | 887 | 135 | 164 | 262 |
| 10000 lines in Chinese | 577 | 125 | 525 | 678 |
| 10000 lines with tabs inside | 868 | 137 | 918 | 1033 |
| 10000 lines with injected text | 2098 | | 1558 | 1615 |
| 1 line of 1000000 characters | 16.4 ms | 0.78 ms | 1.3 ms | 2.6 ms |

### What a line draws

`render_lines`, one run on 2026-12-25, µs for a view of 50 lines, which a page of scrolling draws. "Parts" is all that a view without HTML needs. Upstream has no such step, so its number is that of the HTML.

| | Upstream | Parts, VM | Parts, web | HTML, VM | HTML, web |
|---|---:|---:|---:|---:|---:|
| Code | 104 | 115 | 89 | 202 | 114 |
| Code, white space shown | 180 | 199 | 124 | 380 | 177 |
| Code with 4 decorations in a line | 173 | 160 | 113 | 276 | 147 |
| Vietnamese | 151 | 206 | 148 | 330 | 186 |
| Chinese | 91 | 116 | 81 | 182 | 102 |
| Tabs inside | 135 | 150 | 122 | 264 | 157 |
| Lines of 10000 characters | 14161 | 15870 | 12443 | 25867 | 37447 |

### Where the lines are

`lines_layout`, one run on 2026-12-25, ns, a file of 100000 lines. "Scroll" asks for a view of 50 lines, "a line" is Enter in the middle of the file or its undo, with the view and the height of the text asked after it.

| | Upstream | VM | Web |
|---|---:|---:|---:|
| Scroll, plain lines | 463 | 566 | 429 |
| Scroll, a height on every 100th line | 2906 | 1816 | 1691 |
| Scroll, a space after every 100th line | 1378 | 1010 | 976 |
| Scroll, a height on every 10th line | 4249 | 2415 | 2276 |
| A line, plain lines | 561 | 509 | 325 |
| A line, a height on every 100th line | 3988 | 3831 | 2944 |
| A line, a space after every 100th line | 1963 | 980 | 974 |
| A line, both | 5563 | 4805 | 6708 |
| A line, a height on every 10th line | 29284 | 32102 | 27388 |
| Open, a height on every 100th line | 155282 | 96093 | 103633 |
| Open, one height on all lines | 10840194 | 152 | 238 |

Two rows are behind upstream. The scroll in plain lines was a third one on the VM until 2026-12-26, see "The whole view model". A line in a file with a height on every 10th line, on the VM, and with heights and spaces, on the web, moves one object for each part behind it, as upstream does with its lists. No profile yet; they are 0.1 to 3 µs, and to draw the view takes about 100.

Before the heights moved with the lines, but were computed anew after each edit, a line took 60920 ns on the VM with a height on every 100th line and 658674 with one on every 10th.

### The layout of the view

`view_layout`, three runs on 2026-12-25, medians in ns. "Scroll" goes to another place and asks for its lines, "a line" is Enter or its undo with the size of the content, "a longer line" is a line that is measured and is the longest one.

| | Upstream | VM | Web |
|---|---:|---:|---:|
| 100 lines: scroll | 307 | 400 | 284 |
| 100 lines: a line | 579 | 507 | 362 |
| 100 lines: a longer line | 97 | 113 | 150 |
| 100000 lines: scroll | 554 | 530 | 363 |
| 100000 lines: a line | 733 | 551 | 368 |
| 100000 lines: a longer line | 106 | 111 | 145 |

Behind upstream are scrolling in a small file on the VM, by 0.1 µs, and a longer line, by 0.02 µs on the VM and 0.05 µs on the web. Why was not looked into further: they are asked for once in a picture of 16 ms or once for a line that is measured. The longer line took 0.21 µs on the web before the option was read without a check of its type; a list of three numbers that went away before gained little.

### The view of `fonaco`

The view itself, in a window, beside VS Code 1.151.1 with the same files, in the night to 2026-12-29: Apple M1, its built-in screen of 1440x900 points at 60 Hz, in profile mode, 1200x740 of text, without guides on both sides. The columns with two pixels for each point are what this screen shows. For the others both programs drew one pixel for each point on the same screen. The port and VS Code ran in turn. Each action began in a new text that is not moved to the side, and the letters were typed at the start of a line, 70 for each run, of which the first 10 do not count. Medians in ms, five rounds for the code file and three for the others: the work for one frame, then, behind the stroke, what 99 of 100 frames stay below. "Key" is from the key to the end of the drawing. "GPU" is VS Code with `editor.experimentalGpuAcceleration`. The port is `2f1f0e13`. The program that measured is not in this repository.

**The code file,** 100000 lines of TypeScript, with 3 to 5 runs of one color in a line in the port and 3 to 5 in VS Code:

| | Port, 2 pixels | VS Code | VS Code, GPU | Port, 1 pixel | VS Code |
|---|---:|---:|---:|---:|---:|
| a letter | 4.7 / 5.8 | 4.4 / 19.9 | 5.0 / 21.6 | 5.5 / 6.5 | 4.2 / 19.7 |
| a letter, key | 13.0 | 19.4 | 19.2 | 13.8 | 18.6 |
| Enter | 4.7 / 6.0 | 4.9 / 21.6 | 11.8 / 22.7 | 5.5 / 6.8 | 4.9 / 21.7 |
| Enter, key | 14.0 | 12.8 | 16.9 | 14.6 | 11.9 |
| the cursor down | 4.4 / 5.3 | 5.6 / 21.7 | 5.4 / 22.0 | 5.1 / 6.1 | 5.7 / 21.7 |
| the cursor down, key | 12.4 | 19.9 | 18.9 | 12.7 | 19.7 |
| a selection by one more line | 4.6 / 5.8 | 5.5 / 21.6 | 5.4 / 21.4 | 5.3 / 6.7 | 5.6 / 21.7 |
| a selection by one more line, key | 13.0 | 20.4 | 19.6 | 13.0 | 20.1 |
| a scroll by one line | 4.7 / 5.7 | 4.8 / 21.6 | 4.1 / 21.6 | 5.3 / 6.7 | 4.7 / 20.8 |
| a turn of the wheel | 5.1 / 6.1 | 5.1 / 21.6 | 4.4 / 20.1 | 5.7 / 6.8 | 4.9 / 21.6 |
| a scroll by a page | 7.6 / 18.7 | 17.2 / 20.6 | 15.9 / 20.4 | 7.5 / 23.8 | 17.6 / 20.4 |

From the text to the first picture the code file took 295 ms with two pixels, 290 of them for the text model.

**The hard files.** "Colors" has 97 characters without the spaces in a line, in 56 runs of one color in the port and 42 in VS Code, so the port has a third more to draw. "Chinese" needs a second font. "Long" has lines of 10000 characters.

| | Port, 2 pixels | VS Code | Port, 1 pixel | VS Code |
|---|---:|---:|---:|---:|
| colors: a letter | 8.5 / 11.0 | 3.6 / 4.5 | 8.3 / 13.2 | 3.6 / 4.2 |
| colors: a letter, key | 16.3 | 19.3 | 16.0 | 18.9 |
| colors: Enter | 8.3 / 13.3 | 3.8 / 5.8 | 8.9 / 12.0 | 3.6 / 4.9 |
| colors: Enter, key | 16.8 | 19.2 | 17.0 | 18.5 |
| colors: the cursor down | 7.9 / 13.6 | 5.8 / 21.6 | 8.4 / 13.4 | 5.8 / 21.4 |
| colors: one line | 8.2 / 9.4 | 8.9 / 19.3 | 8.1 / 9.4 | 8.9 / 21.2 |
| colors: the wheel | 8.0 / 9.1 | 9.0 / 14.2 | 7.8 / 8.8 | 9.0 / 11.8 |
| colors: a page | 13.9 / 14.3 | 21.0 / 44.5 | 13.8 / 14.4 | 20.4 / 45.7 |
| Chinese: a letter | 5.9 / 7.0 | 4.7 / 21.7 | 6.7 / 8.2 | 4.6 / 16.0 |
| Chinese: a letter, key | 14.5 | 20.4 | 14.6 | 19.1 |
| Chinese: Enter | 4.8 / 6.2 | 4.6 / 9.2 | 5.6 / 6.8 | 4.8 / 20.9 |
| Chinese: the cursor down | 4.8 / 5.8 | 5.5 / 21.9 | 5.5 / 6.8 | 5.7 / 21.9 |
| Chinese: one line | 6.0 / 7.3 | 6.1 / 21.7 | 6.8 / 8.1 | 18.0 / 22.4 |
| Chinese: the wheel | 6.5 / 8.1 | 6.4 / 22.6 | 7.4 / 8.8 | 18.2 / 22.3 |
| Chinese: a page | 8.1 / 9.8 | 17.1 / 20.3 | 8.0 / 9.2 | 16.6 / 20.6 |
| long: a letter | 8.6 / 11.2 | 7.2 / 9.5 | 8.8 / 12.0 | 7.1 / 8.7 |
| long: a letter, key | 17.4 | 19.7 | 16.6 | 19.4 |
| long: Enter | 8.7 / 12.4 | 4.4 / 22.9 | 8.6 / 12.0 | 4.4 / 21.1 |
| long: one line | 7.4 / 10.3 | 18.8 / 52.8 | 7.5 / 9.8 | 18.3 / 47.0 |
| long: the wheel | 7.5 / 9.7 | 18.9 / 52.7 | 7.5 / 9.7 | 18.5 / 44.6 |
| long: a page | 1.7 / 2.6 | 50 / 525 | 2.1 / 3.3 | 25 / 525 |

In "long" the port did not run in turn with VS Code but later in the same night, because the program that measures had failed there.

- **From the key to the picture the port is ahead,** by 1.5 to 9 ms, in each file and with each key, but for Enter in the code file: 1.2 ms behind with two pixels and 2.7 with one.
- **At 120 Hz each thread has 8.3 ms for a picture.** With two pixels the thread that draws took longer in none of the 2097 pictures of the code file, and the one that builds in 27 of 300 pages. With many colors the one that draws took longer in 40 of 720 pictures with a key, and the one that builds in each page.
- **This table takes the place of one of 2026-12-27,** in which rounds followed each other in one text: the cursor went over lines that Enter had left empty, and the letters had moved the text to the side before the wheel. Its rows of the cursor, of the selection, of Enter and of the wheel did not hold. It was measured on another screen, 1920x1080 with one pixel for each point and 1200x840 of text, so the two do not compare.

**The clock of the machine moves these numbers.** The same scroll by one line with many colors took 4.1 ms in one series of 2026-12-26 and 8.2 in another, where other work came before it. Compare only what ran in turn.

**What is behind VS Code** with lines as elements of the page, and why. The reasons are from a profile of the compiled app in the code file, of the thread that builds and of the one that draws; for the other files they are taken over from it and from the counts below.

| | Behind by | Reason |
|---|---|---|
| a letter, the work of its frame, in each file | 0.3 to 4.9 ms with two pixels | The engine draws all of the window again for each picture. About a quarter of that thread is spent on waiting for Metal and another on text. With many colors there are more runs of text to draw. From the key to the picture the port is ahead |
| Enter, from the key, in the code file | 1.2 ms | The engine draws all of the window again, as for a letter. The work of the frame is not behind any more. Two things that the profile showed are done, see "Enter computes no options" below |
| colors and long: Enter, the work of its frame | 4.3 to 4.5 ms | As a letter: all runs of the window are drawn again. In long lines 5.4 ms are the build. Not profiled on its own. From the key the port is ahead |
| colors: the cursor down and a selection; long: the cursor down | 2.1, 3.0 and 2.3 ms | As a letter |
| Chinese: a selection | 0.6 ms | As a letter |

- **A letter is behind VS Code for the work of a frame, and ahead from the key to the end of the drawing.** On macOS the engine draws the whole window for each picture, while Chrome draws only what has changed. What the port does itself is one line: all others keep their paragraph and their picture.
- **A picture for each line,** measured on 2026-12-26, took a letter from 5.9 to 5.0 ms in the code file, from 8.5 to 7.8 with many colors, from 7.2 to 6.5 in Chinese and from 9.3 to 8.6 in long lines, in every round. Before, each frame recorded all runs of all lines again: 2.3 ms for 40 lines with 100 colors each, and 0.08 with pictures. A line gets one when it is drawn for the second time, so that scrolling by pages makes none.
- **What is left of a letter with many colors:** 2.5 ms to build and 5.5 to draw. With ten colors in a line it is 1.9 and 3.0. The changed line itself takes about 0.24 ms, to lay out and to record. Most of the rest is the engine, which draws all runs of the window again. That is why a letter stays behind VS Code. Tried against it: joined parts of the same look, which drew 20 to 25% faster and are in; a picture for each line, which helps to build and not to draw, and is in; and one image of all other lines, which is the next entry.
- **A letter reads the text and the colors of one line.** Each change of the text also tells that decorations have changed, as upstream, and until 2026-12-27 all lines in view were then read again. Now a line first compares its `ViewLineConditions`: all that can change without an event that names the line, such as its decorations and the size of a tab. The build of the frame took 0.92 ms after that and 1.05 before in the code file, 0.83 and 0.94 with Vietnamese comments: the medians of three rounds in turns, without a window and not compiled ahead, on an M1 Pro.
- **Enter computes no options, and mostly makes one line number.** Until 2026-12-28 each new line computed all options again, although only a minimap of size `fit` or `fill` needs that, and the number of the line that the cursor left was laid out anew for its other color. Now that number is kept while the cursor is there, if it was in view before the cursor came and looks like all others. Measured on the same machine in the code file, seven rounds in turns, the medians before and after: what an Enter does before its frame 0.92 and 0.67 ms, the build of the frame 2.74 and 2.65, and for the cursor that goes down a line 1.66 and 1.55. 100 times Enter took 1119 million instructions before and 1064 after, and 100 times down 562 and 549, three rounds each. Nobody sees it in the picture: the key took 14.0 and 13.7 ms, which is less than the rounds differ, and 13.1 in VS Code.
- **Line numbers drawn from single digits were tried and dropped.** On 2026-12-27, on the same machine, 100 letters took 494 million instructions with them and 407 without, 100 times down 616 and 561, and Enter 1144 and 1119, three rounds each: every frame draws five texts in place of one. A step of the zoom would lay out only ten digits for each style.
- **One image of all lines that stay the same was tried twice and left out.** On 2026-12-26, while someone types: for a letter in Chinese it took 4.7 ms instead of 7.7, in long lines 8.5 instead of 9.2, and with many colors 8.7 as before. It needs a rule for when it comes and goes, and one of nine rounds ended with "Model is disposed!", for which nobody has looked for the reason. On 2026-12-27, for the code file, five rounds in turns, with it and without: a letter 5.4 and 5.6 ms, Enter 5.3 and 5.2, a scroll by a line 5.3 and 4.8, the wheel 5.8 and 5.6. So in an ordinary file it gains nothing, and a scroll is rather slower.

**Memory and processor,** in the code file. VS Code is counted twice: the process of the window, and all of them, with the graphics, the extensions and the server for TypeScript. It does much that the view does not have yet, so this does not say that the port is lighter.

| MB, 3 rounds | Port | VS Code, window | VS Code, all |
|---|---:|---:|---:|
| opened | 123 | 696 | 2448 |
| after 2500 pages | 119 | 1040 | 2767 |
| 8 seconds later | 100 | 1038 | 2631 |
| after 30 seconds with the cursor blinking | 113 | 419 | 2028 |

| ms of the processor for 100 actions | Port | VS Code, window | VS Code, all |
|---|---:|---:|---:|
| the wheel | 753 | 1497 | 2195 |
| one line | 739 | 544 | 1052 |
| a page | 927 | 1122 | 1563 |
| a letter | 841 | 6530 | 9077 |
| Enter | 805 | 1729 | 3652 |
| 30 seconds at rest | 468 | 769 | 1719 |

The window alone takes less than the port for one line, because what draws for it is the process of the graphics, which only the last column has. At rest the port took 18 mJ in these 30 seconds, the window of VS Code 513 and all its processes 1005.

The pictures of the lines: without them the code file takes 120 MB after the pages and 101 a little later, which is 7 or 8 less; with many colors there is no difference. Where they come from is open. They are let go with their lines: 7500 frames of scrolling left as much memory with them as without. With many colors a letter takes 32% fewer instructions and 46% less energy with them, and a scroll by a line 25% and 35% less, although its time was not always shorter: 8.2 ms with them and 7.9 without when it was measured once more.

- **At rest only the cursor blinks.** The memory grows then by a second image of the window, which the engine lets go when nothing is drawn, and by what Dart has not collected yet. With 50 changes of the cursor in a second in place of 2, it stayed between 120 and 129 MB over three and a half minutes, so nothing is kept. The cursor of this measurement stood for the one that comes with the next group.

### A letter on Windows

In the night to 2026-12-29: Windows 11, 90 Hz, two pixels for each point, a window of 2406x1407 pixels, Flutter 3.50.3 in profile mode with Impeller, which draws with OpenGL ES over Direct3D there. 70 letters at the start of a line, about one in 17 ms, of which the first 10 do not count. Medians in ms of the thread that draws, one number for each round:

| | Runs in a line | Letters in a line | a letter | the wheel |
|---|---:|---:|---:|---:|
| real code, the code file of "The view of `fonaco`" | 5 | 31 | 8.7, 8.5 | 5.6, 5.9 |
| dense lines, made by a program | 15 | 55 | 12.6, 12.0 | 7.5, 7.9 |
| "colors" | 56 | 97 | 16.5, 15.4 | 16.1, 15.7 |

VS Code itself has 3 to 5 runs in a line of the code file and 17 in the dense one, so 9 ms are what a user gets with TypeScript, a little more than the 8.3 of 120 Hz. The table of the widgets was made with the dense file.

**The reason is one draw command for each run of one color.** In a trace of 12.3 ms for a letter in the dense file, 7.2 went into handing the commands to OpenGL (`RenderPassGLES::EncodeCommandsInReactor`), 3.4 into preparing them and 0.6 into showing the picture. The same page with other ways to draw:

| A letter in the dense file | Drawing |
|---|---:|
| as it is | 12.1 |
| all text in one color | 6.6 |
| and without line numbers | 5.7 |
| a quarter of the pixels, one round | 8.7 |
| Skia in place of Impeller | 3.8 |

So it is the work for the commands, and pixels count less. **The wheel is faster because its frames follow each other:** with a letter in every frame the letter takes 6.9 ms, and the wheel at the pace of the letters 11.5. That fits a processor that slows down between two letters. Its clock was not measured.

**The smallest example** needs no editor: a page of 34 lines in a `CustomPainter`, each a picture of one paragraph, painted again for each letter.

```dart
void paint(Canvas canvas, Size size) {
  for (final (i, line) in lines.indexed) {
    canvas
      ..save()
      ..translate(0, i * 21)
      // A paragraph with 8 or with 20 parts, each of another color than the last
      ..drawPicture(line)
      ..restore();
  }
}
```

| A letter, drawing | 8 parts | 20 parts |
|---|---:|---:|
| Flutter 3.50.3 | 8.5 | 11.6 |
| Flutter `f3407dd0ad`, the master of 2026-12-28 | 7.0 | 10.3 |
| 3.50.3 with Skia | 2.9 | |
| the page without text | 1.8 | |

**The newest Flutter takes 10 to 20% less** and does not solve it: in the editor, one round, 7.5 ms for a letter in real code and 14.3 in "colors". On the M1, with Metal, the sample page with 8 parts takes 2.7 ms, so there it is no problem.

**Tried on the sample page and dropped:**

- One paragraph for each color of a line, with spaces for the rest: 11.4 ms with 8 parts and 12.7 with 20, so slower. The parts were joined where they could be, but the engine lays a command for each run of each line in any case.
- One image of all lines but the changed one: 2.5 for a letter, but 14.2 for the wheel.
- An image for each 8 lines, or for each line: 2.3 and 3.1 for a letter, 5.9 and 6.5 for the wheel, but the whole frame of the wheel then takes 43 and 76 ms.
- The other way of Impeller to draw shapes, `impeller-use-sdfs`: no difference.
- Skia is a switch of the application and not of the view. It is a control here and no way out.

**What was done about it:** plain letters come from images that hold them, see the next section. The numbers above are those without it.

### Keys while a large file gets its colors

On 2026-12-30: Windows 11, 90 Hz, two pixels for each point, Flutter 3.50.3 in profile mode, priority normal, a file of 50000 lines with the grammar of TypeScript through `avide_textmate`. A program of its own opened the text anew, sent Ctrl+End 150 ms later, and the app noted when it had the key. Three rounds in turns, ms:

| From the key to the app that has it | Median | 90% | Longest |
|---|---:|---:|---:|
| before, 24 keys | 555 | 632 | 669 |
| now, 24 keys | 1.8 | 3.9 | 5.8 |
| without a grammar, 24 keys | 3.0 | 4.4 | 4.5 |
| before, three such files at the same time, 12 keys | 1224 | 1684 | 1890 |
| now, three such files, 18 keys | 2.2 | 4.4 | 5.0 |

- **What it was:** no key came before the background had colored the whole file, see [view.md](view.md), "On Windows `setTimeout0` lets the keys and the mouse through".
- **The background takes longer, but does no more work.** Without input it needs 0.69 to 0.86 s for the file, and 0.57 to 0.76 before: this is the pause for a timer of the window. With a mouse that sends 1000 moves a second it takes 1.1 to 1.5 s. If each step made a pause for that mouse, it would be 2.3 s. With PageDown held down it takes about 2 s, and most of that goes into the pictures.
- **A timer of the window of 14 ms,** as the engine has one for a scroll of the touchpad, did not come once in the first half second. Now it comes about 10 times. No touchpad was tried.
- **A letter while nothing gets colors** is not concerned: then nothing starts one timer after the other.

### Text from an atlas of glyphs

Added on 2026-12-29, see [glyph_atlas.md](glyph_atlas.md) for its form. Milliseconds for one picture, median of three runs, with the file of many colors: without the atlas, with it, and VS Code. Windows has 90 Hz and the integrated graphics of the section above, the Mac is an M1 Pro with 120 Hz and two pixels for each point. "Key" is from the key event to the end of the drawing, which is not yet the screen, see below.

| | Windows | macOS |
|---|---:|---:|
| a letter | 24.1, **7.2**, 13.0 | 5.2, **4.4**, 4.9 |
| a letter, from the key | 31.4, **14.1**, 21.8 | 9.7, **8.8**, 7.9 |
| a page | 44.9, **13.7**, 36.3 | 19.2, **4.1**, 12.2 |
| the wheel | 26.8, **8.4**, 23.2 | 4.3, **3.2**, 9.5 |
| the size of the window | 22.1, **6.8** | 3.4, **3.5** |
| a step of the zoom | 51.0, **51.7** | 38.7, **38.9** |

On Windows all programs ran with normal priority. VS Code was not measured for the last two rows.

**On the screen a letter on Windows is as early as in VS Code or a little earlier.** A program of its own sent the key and watched the picture of the screen, in three rounds in turns with 360 letters for each row (180 for the last), with the same file and font in a window of 1500x1000, and all programs with normal priority:

| ms from the sent key to the changed pixels | median | the rounds | 10th and 90th percentile |
|---|---:|---:|---:|
| VS Code | 27.8 | 27.6 to 28.1 | 22.4, 34.5 |
| the port, with the atlas | 25.4 | 24.8 to 26.6 | 18.5, 33.7 |
| the port, without it | 34.5 | 34.0 to 34.8 | 27.7, 41.9 |
| a Flutter application that only fills a rectangle | 21.8 | 21.3 to 22.4 | 15.5, 29.5 |

The atlas brings 9.1 ms there and is 2.4 ahead of VS Code in the median. In the slowest tenth the two are equal within the scatter. Most of each number is the method, the system and Flutter itself, as the last row shows. The port had the correction of #324 for this: without it a language that names no brackets makes each letter about 4 ms later, because half of the file is read again. #323 has the setup, and two mistakes of earlier runs.

**Worse, or without a gain:**

- **The start of a scale, a fade or a turn around the editor.** The engine then needs paragraphs for all lines, which the atlas had made needless. On the Mac the worst picture took 4 ms without the atlas and 6 with it, and 5 and 7 for a fade. On Windows the two were equal within the scatter: 44 ms and 34 for a scale, 45 and 45 for a fade, 34 and 38 for a turn, without the atlas and with it, where the worst pictures of nine starts reached from 30 to 56. Paragraphs are made for one millisecond in each picture, so that this lasts about 16 pictures. With 3 ms it was 6, but the worst picture was longer.
- **The first picture of a `SnapshotWidget`:** 1 to 4 ms more.
- **A step of the zoom:** equal.
- **Vietnamese in Menlo:** equal, as those letters stay paragraphs.
- **Memory:** on Windows less with colored code, except after the zoom, and more with Vietnamese. Private memory in MB, median of three runs:

  | | first letters | wheel | pages | zoom | several editors | at the end |
  |---|---|---|---|---|---|---|
  | Colored code, paragraphs | 368 | 373 | 370 | 351 | 363 | 361 |
  | Colored code, atlas | 357 | 333 | 337 | 354 | 346 | 332 |
  | Vietnamese, paragraphs | 317 | 315 | 319 | 320 | 317 | 314 |
  | Vietnamese, atlas | 341 | 333 | 331 | 327 | 356 | 336 |

  Single runs of one kind differ by up to 14 MB. The rows for Vietnamese were measured again on 2026-12-30.

  **It is a fixed amount and does not grow.** On Windows, median of three runs in turns, before the change (`main`) and after it, each after so many steps and after a minute at rest:

  | | start | 190 | 380 | 570 | at rest |
  |---|---|---|---|---|---|
  | Zoom of the editor | 372, 372 | 353, 353 | 370, 371 | 359, 361 | 363, 366 |
  | Zoom of the application | 359, 370 | 357, 357 | 354, 361 | 365, 365 | 361, 340 |
  | Size of the window | 371, 374 | 351, 352 | 363, 334 | 365, 334 | 365, 334 |

  Several Vietnamese editors, one after another, had 320 before and 340 after with 12 of them, 320 and 332 with 24 and with 36, and 313 and 323 at rest. The 356 of the table are a peak after six. The graphics alone took between 5 MB less and 9 more, and do not grow either. On macOS the zoom of the application went up and down between 202 and 213 MB over 1710 steps, and between 194 and 205 without the atlas. After a minute at rest both had 178. At most 15 images were open.

  After many kinds of work in one application, 200 steps of each, the zoom of the application left 387 with the atlas and 369 without it, but 368 and 377 with 600 steps. On macOS Vietnamese takes 188 and not 177 after the first letters, 195 and not 175 with several editors, and 101 and not 87 at the end. Colored code is between 10 less (pages) and 9 more (after the zoom). The atlas itself had 0.3 to 2.8 MB, and at most 4 are allowed. The rest are the images that are made to look at letters, see [glyph_atlas.md](glyph_atlas.md).
- **From the key to the picture on the Mac** VS Code is still ahead, by 0.9 ms. The work of the frame is not the reason, as it is shorter here.

**With less work the machine needs less:** for a letter on Windows the processor worked 10 ms and not 31 for each picture, and for the wheel 10 and not 29. On the Mac a letter took 0.7 mJ and not 8.7, the wheel 1.0 and not 12.3, and a page 10 and not 55. A letter gains less time there than work: it needs 9 million instructions and not 51, but the processor then runs slower. The typing itself, the same code in both, took 0.56 ms and not 0.16.

### Zoom, theme and a letter in long lines

On 2026-12-27, the compiled app and VS Code 1.151.1 on an Apple M1 with a screen of 60 Hz, five rounds in turns; medians in ms, from the step to the end of the drawing of the first picture that shows it. "Before" measured all widths again after each of these steps, "now" adds them up or takes them over, see "The width of a line is added up" in `view.md`. The window has 40 rows. "Long" is 200 lines of 9000 characters with Vietnamese, "comments" 10000 lines of up to 100 characters with Vietnamese, "code" 100000 lines.

| | Before | Now | VS Code |
|---|---:|---:|---:|
| Long: a step of the zoom | 294 | 126 | 1704 |
| Long: another theme | 160 | 163 | 4105 |
| Long: a letter, the work of its frame | 11.5 | 8.8 | 27.6 |
| Long: a letter, from the key | 17.3 | 16.6 | 49.0 |
| Long: 99 of 100 frames of the wheel take less than | 30.7 | 9.2 | 180 |
| Comments: a step of the zoom | 36 | 39 | 45 |
| Comments: another theme | 32 | 32 | 35 |
| Comments: a letter, the work of its frame | 6.6 | 6.7 | 4.9 |
| Comments: a letter, from the key | 15.0 | 15.2 | 19.3 |
| Code: a step of the zoom | 42 | 40 | 68 |
| Code: another theme | 30 | 29 | 77 |
| Code: a letter, the work of its frame | 5.8 | 5.5 | 4.2 |
| Code: a letter, from the key | 14.3 | 13.9 | 18.4 |

An older number for a step of the zoom in long lines, 65 ms for VS Code, was for something else: its code alone in a headless Chrome, up to the layout. Here it is the application, up to the picture.

In the ordinary files the rounds of "before" and "now" overlap. The step of the zoom and the theme of VS Code in long lines are from four rounds, and its theme changes the whole window, not only the editor.

- **Another theme gains nothing.** In long lines the command takes 31 ms, the build 129 and the drawing 3, as before. So the widths were not what it costs: in a profile of the app that was not compiled ahead, most of the build is spent on making the lines again and cutting them into pieces.
- **A step of the zoom in an ordinary file** is 3 ms of command, 19 of build and 4 of drawing with the comments, and 11, 17 and 3 with 100000 lines. The rest is waiting for the next frame. Where the frame spends its time was sampled in the app without a window and not compiled ahead, on an M1 Pro, 600 steps in a row for each action:

| Share of the frame, without the drawing by the engine | Comments | Code |
|---|---:|---:|
| The engine lays out the lines | 43% | 36% |
| The engine lays out the line numbers | 19% | 28% |
| The lines are made and cut into pieces | 13% | 10% |
| The rest of the line numbers | 5% | 4% |
| Everything else | 20% | 22% |

  Making a paragraph before any text is in it, mostly the default fonts that the engine sets up each time, is 15% and 17% of the frame and part of the first two rows. All this can only be taken as shares: a step built for 5 ms there and for 17 to 19 in the compiled app on the M1. There the window had 28 rows in place of 40, and without the rest between two steps a step takes about a fifth less; that does not explain all of it. The remainder is open, and needs a profile of the compiled app.
- **Characters that end a line for the engine** are looked for once in a whole line since then, and no more in each of its parts, of which a long line has thousands. In the app without a window the build for another theme took 112 ms before in long lines and 87 after, and with the comments 6.8 and 5.5; the middle of three rounds, while other work ran. The table above is from before that.

Counted on 2026-12-27, how often the engine lays out a piece of about 200 characters, with 50 lines of 10000 characters of code with Vietnamese in view; the numbers of the lines are not counted:

| | Before | Now |
|---|---:|---:|
| First picture, and 200 ms later | 2500 | 50, and the widths of the font |
| A step of the zoom | 2550 | 50, and the widths of the font |
| A letter, and 200 ms later | 50 | 1 |
| Another theme, and 200 ms later | 2500 | 50 |
| Other colors in 36 lines, and 200 ms later | 1800 | 36 |

The widths of the font are three short texts and one for each letter that is not ASCII, here 4. What is left is what is drawn. Lines of 100 characters are as before: each is drawn whole and gives its width with that.

**The memory with the widths added up and taken over,** measured on 2026-12-27 in the same way, 3 rounds, medians in MB; VS Code with all its processes.

| | Long: before | Now | VS Code | Code: before | Now | VS Code |
|---|---:|---:|---:|---:|---:|---:|
| opened | 137 | 141 | 3345 | 123 | 123 | 2446 |
| after the wheel | 149 | 142 | 3945 | 134 | 134 | 2350 |
| after 100 letters | 151 | 154 | 4152 | 141 | 141 | 2191 |
| after the zoom | 142 | 145 | 4298 | 144 | 144 | 2152 |
| after other themes | 113 | 124 | 6196 | | | |
| after 2500 pages | 117 | 127 | 1619 | 132 | 132 | 2539 |
| 8 seconds later | 100 | 108 | 1620 | 113 | 113 | 2474 |
| the cursor blinks | 123 | 128 | 2274 | 120 | 133 | 1892 |
| after 30 seconds of that | 116 | 121 | 1932 | 113 | 113 | 1800 |

In long lines the port takes 3 to 11 MB more in most states, for the widths that it keeps, and 7 less after the wheel. The 13 MB more in the code file when the cursor begins to blink are the moment of one collection and nothing that is kept: with the collections of the VM written down beside the states, three times in each build, the same idle collection came before this state without the change and after it with it. The heap of Dart was equal, 31.7 of 35.2 MB, and so were the graphics; after the collection both had 113.5 to 114 MB.

### The whole widget

On 2026-12-28, headless in a test and not compiled, on an M1 Pro, so that only the ratios count: `CodeEditorView`, which an application uses, against `EditorViewport` in `EditorInput`, with the same `CodeEditor`. The text has 100000 lines. 12 runs of each side in turns, each with 6 blocks of 300 frames after four that do not count. The numbers are the median of the ratios and their middle half.

| | Time | Instructions |
|---|---:|---:|
| a letter | 0.990 (0.985 to 1.007) | 1.002 (1.001 to 1.003) |
| a scroll by the position | 1.008 (1.003 to 1.012) | 1.002 (1.002 to 1.002) |
| the wheel, as an event of the mouse | 1.002 (0.994 to 1.016) | 0.998 (0.997 to 0.998) |
| finding what is under the mouse | not measured | 1.016 (1.008 to 1.021) |

So the widget adds no more than a trace. What is under the mouse takes some 260 instructions more, of 16100 each time.

### A letter, with edits told in their order

On 2026-12-28, compiled, on an M1 Pro: a letter in the first of one or two `CodeEditor`s that show one text of 100000 lines, without a picture. After against before the change with which all view models follow an edit before anybody hears of it, see [model.md](model.md), "Text model". 12 runs of each side in turns, each with 9 blocks of 3000 letters after four that do not count. The numbers are the medians, and in brackets the smallest and the largest ratio. Other programs ran at the same time, so only the instructions are given.

| | Ratio of the instructions |
|---|---:|
| one editor | 1.004 (0.988 to 1.026) |
| two editors | 1.002 (1.001 to 1.003) |

### Zones between the lines

On 2026-12-28, headless in a test and not compiled, on an M1 Pro, so that only the ratios count. The file has 100000 lines, the frames come one after the other, and the runs of the two sides take turns. In each run 6 blocks of 300 frames for each row, after four blocks that do not count. A number is the median of the ratios of the runs, and in brackets is their middle half. The instructions are those of the whole process.

**An editor without a zone and without a builder,** against the version before the widgets in zones, 12 runs:

| | Time | Instructions |
|---|---:|---:|
| a letter | 1.008 (0.927 to 1.043) | 0.998 (0.997 to 0.999) |
| a scroll by the position | 1.009 (0.979 to 1.023) | 0.996 (0.994 to 0.998) |
| the wheel, as an event of the mouse | 0.984 (0.976 to 1.017) | 1.009 (1.007 to 1.010) |

The 0.9% more for an event of the wheel are small but no noise. The zones lie beside what listens to the mouse for the text, and so the way to what is under the mouse goes through a few more boxes: that is 2600 instructions for each time, uncompiled. Where the rest comes from was not looked at.

**1000 zones whose widgets are kept and were all shown once,** against 1000 that are not kept, 3 of them in view, 6 runs:

| | Time | Instructions |
|---|---:|---:|
| a letter | 0.952 (0.786 to 0.965) | 0.940 (0.939 to 0.941) |
| the wheel | 0.865 (0.744 to 0.908) | 0.953 (0.951 to 0.954) |

With the wheel they take less, as nothing is built when a zone comes back. Why a letter takes less too was not looked at. 1000 zones that are not kept take as many instructions as 60, 0.998 for the wheel in a series before this one.

Before a frame looked only at the zones in view, it took 1.94 times the instructions and 1.64 times as long for the wheel, and 1.90 and 1.83 times for a letter.

### Content widgets and overlay widgets

On 2026-12-28, headless in a test and not compiled, on an M1 Pro: an editor that has none of them, against the version before them. The file has 100000 lines. 8 runs of each side in turns, each with 6 blocks of 300 frames for each row after four that do not count. The numbers are the medians of the ratios, and in brackets the smallest and the largest. Other programs ran at the same time, so only the instructions are given.

| | Ratio of the instructions |
|---|---:|
| a letter | 0.998 (0.976 to 1.003) |
| a scroll by the position | 1.000 (0.955 to 1.007) |
| the wheel, as an event of the mouse | 1.000 (0.968 to 1.011) |
| finding what is under the mouse | 1.000 (0.958 to 1.021) |

On the same day, an editor that has a builder for both kinds and an `Overlay` but no widget that overflows, against the version before those could. 6 runs of each side in turns, 6 blocks each after four that do not count:

| | Ratio of the instructions |
|---|---:|
| a letter | 1.000 (0.987 to 1.003) |
| a scroll by the position | 0.993 (0.983 to 0.999) |
| the wheel, as an event of the mouse | 1.000 (0.985 to 1.002) |
| finding what is under the mouse | 1.080 (1.060 to 1.113) |

Finding what is under the mouse passes one more element, where these widgets would be. It takes a few microseconds, once for each event of the mouse.

**In a debug build an editor with a widget that overflows is slow, and that is Flutter.** A letter takes about five times the instructions and finding what is under the mouse more than two hundred times. `_RenderTheater._childrenInHitTestOrder` in `overlay.dart` is a `sync*` function that goes through the iterator of another one, `_createChildIterable`, which has something to give once an `OverlayPortal` is shown. In the JIT of Dart that gets slow after a while. A compiled copy of the two functions takes 167 ns. So nothing is in the `Overlay` while no widget overflows. It has not been reported to Flutter. The smallest example, with Flutter 3.50.3 on macOS, as a test and without this editor:

```dart
testWidgets('hit tests with a portal', (tester) async {
  final controller = OverlayPortalController()..show();
  await tester.pumpWidget(
    Directionality(
      textDirection: .ltr,
      child: Overlay.wrap(
        child: OverlayPortal(
          controller: controller,
          overlayChildBuilder: (_) => const SizedBox(),
          child: const ColoredBox(
            color: Color(0xff000000),
            child: SizedBox.expand(),
          ),
        ),
      ),
    ),
  );
  for (var block = 0; block < 16; block++) {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 2000; i++) {
      tester.binding.hitTestInView(
        HitTestResult(),
        const Offset(60, 40),
        tester.view.viewId,
      );
    }
    print('${watch.elapsedMicroseconds / 2000} µs');
  }
});
```

A hit test takes 0.7 to 1.3 µs in the blocks 5 to 14 and 356 µs in the last one. Without `show()` it takes 0.5 µs at the end.

### Widgets beside VS Code, in a window

In the night to 2026-12-29: Windows 11, 90 Hz, two pixels for each point, the port in profile mode and VS Code 1.151.1 in turns, 6 rounds, every second one in the other order. The file has 100000 lines. 70 letters are typed for each run, because more would push the text out of view, and the wheel turns 70 times; the first ten do not count. VS Code shows the file with colors only, without a server for the language. The widgets are a list of 12 rows at the cursor and a search box in the corner, in VS Code its own suggestions and its own search box. Medians in ms, the work for one frame and, behind the stroke, from the key to the end of the drawing:

| | Port, no widget | both in the editor | both over its edge | over its edge, each letter changes the list | VS Code, no widget | with both |
|---|---:|---:|---:|---:|---:|---:|
| a letter | 15.6 / 21.6 | 16.0 / 22.3 | 16.5 / 22.8 | 17.6 / 24.2 | 6.1 / 9.7 | 9.3 / 16.4 |
| the wheel | 12.9 | 12.6 | 12.5 | 12.6 | 20.6 | 22.7 |

Without a widget the two threads take, in ms:

| | Port, build | Port, drawing | VS Code, main thread | VS Code, drawing |
|---|---:|---:|---:|---:|
| a letter | 1.9 | 12.2 | 3.7 | 0.7 |
| the wheel | 2.3 | 8.2 | 7.2 | 3.7 |

- **The widgets are not what is behind.** A list that changes with each letter adds 2.0 ms to a frame and 2.6 from the key to the picture, in VS Code 3.2 and 6.7. With the wheel they add nothing in the port. The list of the port has plain rows, without icons and without what finds and sorts the suggestions, so that the difference is too large.
- **A letter was behind, and that was the drawing.** The reason is under "A letter on Windows", and what was done about it under "Text from an atlas of glyphs". These numbers are from before. Its frame took longer than the 11.1 ms of one picture in 231 of 240 cases without a widget, and in 162 of them one thread alone did. In VS Code it was 61 of 403, and with its widgets 194 of 521.
- **At 120 Hz, as on an M1 Pro, one thread has 8.3 ms for a picture,** and on this machine the port would miss that often. Without a widget its drawing alone takes longer for a letter in at least 342 of 600 frames, and for the wheel in 132 to 383 of 600. These are bounds, because only the percentiles of each run were kept. In VS Code the main thread takes longer in 84 of 1290 frames of the letters and in 111 of 529 of the wheel, and drawing in none of 369 and in 12 of 537. With the widgets a letter takes longer in at least 331 of 600 in the port, and in 705 of 1180 on the main thread of VS Code. An M1 Pro was not measured here.
- **The wheel is ahead.** 4 of 240 pictures came late in the port and 6 of 784 in VS Code.
- **Memory,** all processes: 369 MB in the port without a widget and 365 with the list that changes, 1549 and 1687 MB in VS Code.
- **To let widgets overflow the editor costs nothing without one,** also in a window: against the version before, 6 runs of each in turns, a letter takes 15.8 ms and not 16.0, and the wheel 12.1 and not 12.6. The `Overlay` around the editor costs nothing either: 15.6 with it and 15.7 without, 4 runs of each.

### Signs in the margin

On 2026-12-28, headless in a test and uncompiled, on an M1 Pro, so that only the ratios count. The runs of the sides took turns, 8 of each, and in each run 6 blocks of 300 frames for each row, after four blocks that do not count. A number is the median of the ratios of the runs to the version before the signs, with the middle half in brackets for the time. The middle half of the instructions, which are those of the whole process, is nowhere wider than 1% of its number.

**An editor without a decoration:**

| | Time | Instructions |
|---|---:|---:|
| a letter | 0.997 (0.991 to 1.002) | 1.003 |
| Enter | 1.006 (1.000 to 1.006) | 1.003 |
| the wheel | 1.001 (0.996 to 1.009) | 1.003 |

**With decorations, one in each of the 40 lines in view,** against an editor without any in the version before:

| | A letter: time, instructions | Enter | The wheel |
|---|---:|---:|---:|
| 1000 icons beside the line numbers | 1.15, 1.14 | 1.24, 1.31 | 1.17, 1.20 |
| 1000 signs in the glyph margin | 1.32, 1.31 | 2.36, 2.55 | 1.24, 1.27 |
| 10000 signs in the glyph margin | 1.32, 1.33 | 13.5, 14.2 | 1.26, 1.29 |
| 10000 decorations of another kind | 1.11, 1.10 | 1.12, 1.12 | 1.03, 1.02 |
| the same 10000 in the version before | 1.11, 1.11 | 1.10, 1.11 | 1.02, 1.01 |

A letter does not get slower with more signs in the file, because the lanes stay as they are when no sign gets another line. Enter gives all signs after the cursor another line, and then the lanes of the whole text are found again: 0.4 ms more with 1000 signs and 4 ms more with 10000, uncompiled. Upstream does this after each letter too. It has not been measured beside this.

### Signs for spaces and tabs

On 2026-12-28, headless in a test and uncompiled, on an M1 Pro, so that only the ratios count. One operation at a time, with the runs of all sides in turns, 5 of each, and in each run 6 blocks of 300 frames after four blocks that do not count. A number is the median of the ratios of the runs to the version before the signs, and in brackets is their middle half. The instructions are those of the whole process. The load was between 7 and 20, so the times are only a hint. Against VS Code this is open, on the second Mac.

| Instructions | `none` | `selection`, the usual setting | `all` |
|---|---:|---:|---:|
| a letter | 0.984 (0.980 to 0.988) | 0.990 (0.980 to 0.991) | 1.152 (1.135 to 1.197) |
| Enter and undo | 0.995 (0.988 to 0.996) | 0.997 (0.991 to 1.001) | 1.221 (1.216 to 1.222) |
| the wheel | 0.998 (0.985 to 0.999) | 0.998 (0.990 to 0.998) | 1.214 (1.213 to 1.227) |
| a drag over all lines in view | 0.984 (0.980 to 0.991) | 1.142 (1.135 to 1.146) | 1.068 (1.065 to 1.083) |

| Time | `none` | `selection` | `all` |
|---|---:|---:|---:|
| a letter | 0.91 | 1.22 | 1.44 |
| Enter and undo | 0.85 | 0.90 | 1.03 |
| the wheel | 1.07 | 1.00 | 1.15 |
| a drag over all lines in view | 0.98 | 0.96 | 1.12 |

In the rows but the last nothing is selected. So without a sign in view they cost nothing, and with all signs of 40 lines in view 7% to 22% more. The 1.22 for a letter with `selection` was the load: measured again the same day with 8 runs of each side and a load of 2.5 to 4, it took 1.003 times as long (middle half 0.983 to 1.011).

### Guides of the indentation and of the brackets

On 2026-12-28, headless in a test and uncompiled, on an M1 Pro, so that only the ratios count. The runs of the sides took turns, 5 of each, and in each run 6 blocks of 300 frames after four blocks that do not count. A number is the median of the ratios of the runs to the version before the guides, and in brackets is their middle half. The text has 100000 lines, 40 of them in view. The load was between 2 and 5, but 6.7 to 8.6 for a letter, and it fell from 7.5 to 3.2 during Enter.

| Instructions | without guides | the usual setting | with those of the brackets |
|---|---:|---:|---:|
| a letter | 1.002 (0.998 to 1.005) | 1.091 (1.083 to 1.094) | 1.682 (1.675 to 1.685) |
| Enter and undo | 0.995 (0.990 to 0.998) | 1.140 (1.137 to 1.153) | 1.360 (1.360 to 1.362) |
| the wheel | 1.016 (1.014 to 1.016) | 1.113 (1.100 to 1.114) | 1.209 (1.208 to 1.215) |
| the cursor to another line | 1.015 (1.012 to 1.020) | 1.174 (1.173 to 1.181) | 1.557 (1.556 to 1.558) |

| Time | without guides | the usual setting | with those of the brackets |
|---|---:|---:|---:|
| a letter | 1.01 | 1.10 | 1.69 |
| Enter and undo | 1.05 | 1.13 | 1.46 |
| the wheel | 1.02 | 1.10 | 1.20 |
| the cursor to another line | 1.00 | 1.15 | 1.47 |

With the usual setting a letter takes 4.89 million instructions and not 4.49. To ask for the guides of the 40 lines in view takes 0.09 of these 0.40 million, and the active one 0.007, when nothing has changed. The rest is to read the changed line again, to find the places of the guides and to compare them with those that are painted; how it divides was not measured. Nothing is painted for such a letter. Before the indentations of the lines were kept a letter took about 7 million.

With the guides of the brackets a letter takes 3 million more, for the brackets of the lines in view, which are asked for again after each letter, as in upstream. This is not the usual setting.

**Beside VS Code, in a window,** on 2026-12-28: Windows 11, 90 Hz, two pixels for each point, the port in profile mode and VS Code 1.151.1 in turn, 5 rounds, 200 frames for each action. The file has 100000 lines, and each run began with a new text. Medians in ms, the work for one frame and, behind the stroke, from the key to the end of the drawing:

| | Port, without guides | the usual setting | with those of the brackets | VS Code, without guides | the usual setting | with those of the brackets |
|---|---:|---:|---:|---:|---:|---:|
| a letter | 10.2 / 17.1 | 10.9 / 17.7 | 11.4 / 18.3 | 8.6 / 12.6 | 9.0 / 13.0 | 8.9 / 13.3 |
| Enter | 11.0 / 17.9 | 11.7 / 18.3 | 12.3 / 19.1 | 10.2 / 25.7 | 11.3 / 27.7 | 11.7 / 27.6 |
| the cursor down | 12.2 / 18.9 | 12.5 / 18.7 | 13.2 / 19.3 | 13.6 / 18.1 | 14.9 / 20.1 | 15.1 / 20.7 |
| the wheel | 10.6 | 11.4 | 11.1 | 15.6 | 16.5 | 16.1 |

- **The guides are not what is behind.** With the usual setting they take 0.3 to 0.8 ms of a frame in the port and 0.4 to 1.3 in VS Code. Those of the brackets add 0.7 at most, so the brackets of a line are not kept until an edit concerns them.
- **The row of a letter does not hold for a full page.** The 200 letters were typed in one line, and after about 70 the text leaves the view to the side, so that most of them were measured on a page that was almost empty. The same holds for what the guides add to a letter. In the port alone, in another app, 200 letters took 13.0 ms a frame and 70 took 15.6. VS Code typed in the same way there, but was not compared for it. For a full page see "Widgets beside VS Code, in a window".
- **The server of TypeScript ran beside VS Code,** in spite of the flag to disable it. In one run each, VS Code took 3386 MB with it and 1571 without it. What it does to the frames is not known.
- **Compare the two programs with care.** The text of the port had about three colors and no colored brackets, that of VS Code more colors and colored brackets. So the port had less to draw, and what it is ahead by is too much. The guides themselves are compared within one program each.

### Rulers, wrapped lines and blocks

On 2026-12-28, headless in a test and uncompiled, on an M1 Pro, so that only the ratios count. The sides took turns, 3 runs of each. The instructions are those of the whole process, as medians of the ratios to the version before these parts, with the smallest and the largest in brackets. The load was between 6 and 12, so there are no times here. Beside VS Code this has not been measured.

| Instructions | none of them | with a block of two lines at every eighth line | with two rulers and the sign, lines wrapped at 30 |
|---|---:|---:|---:|
| a letter | 0.996 (0.995 to 0.998) | 1.039 (1.037 to 1.040) | 1.016 (0.999 to 1.024) |
| Enter and undo | 0.995 (0.993 to 0.996) | 1.059 (1.059 to 1.070) | 1.057 (1.056 to 1.059) |
| the wheel | 1.000 (0.999 to 1.000) | 1.059 (1.054 to 1.064) | 1.070 (1.066 to 1.073) |
| the cursor to another line | 0.997 (0.994 to 1.003) | 1.077 (1.075 to 1.092) | 1.002 (0.999 to 1.004) |

Without them they cost nothing. The last column is compared with the same wrapped text without rulers and sign.

### Marks at the scrollbar

On 2026-12-28, on an M1 Pro. The benchmark `overview_marks` finds the marks of a text with 20000 lines, compiled, 3 runs. Painting is in neither side. In milliseconds for one Enter or one undo, the smallest and the largest run in brackets:

| Marks | Upstream, Node | Port, compiled | |
|---|---:|---:|---:|
| 100 | 0.117 (0.103 to 0.180) | 0.034 (0.033 to 0.044) | 0.29 |
| 1000 | 0.526 (0.523 to 0.548) | 0.328 (0.324 to 0.373) | 0.62 |
| 10000 | 4.79 (4.47 to 4.83) | 3.34 (3.33 to 3.96) | 0.70 |
| 100, lines wrapped | 0.191 (0.183 to 0.199) | 0.047 (0.046 to 0.047) | 0.24 |
| 1000, lines wrapped | 0.664 (0.610 to 0.672) | 0.416 (0.394 to 0.437) | 0.63 |
| 10000, lines wrapped | 6.01 (5.99 to 8.36) | 4.46 (4.00 to 4.90) | 0.74 |

- **Upstream does this with each letter and each step of the cursor,** the port only with other lines, other marks or a letter in a wrapped line.
- **Asked again with nothing changed, the port takes 1.3 to 2.2 times as long** with 100 and 1000 marks, and 0.9 to 1.3 times with 10000: with 1000 marks 0.12 ms and not 0.09. It does not ask then.
- **Compiled to JavaScript** Enter takes 0.4 to 1.0 times as long as upstream with up to 1000 marks. With 10000 it takes 1.3 to 1.7 times as long. The aim is the compiled app, so this was left.
- **Nothing of the decorations is kept,** only the marks as they are painted. Those of one color that follow each other in one lane and touch are one, so that marks in one lane are not many more than the ruler has pixels. Marks that take turns between two lanes stay apart, as upstream.

The whole view, headless in a test and uncompiled, so that only the ratios count: instructions against the version without the ruler, 3 runs in turns, a text of 100000 lines. The load was between 5 and 14.

| | no mark | 1000 marks | 10000 marks |
|---|---:|---:|---:|
| a letter | 1.00 | 0.99 | 1.00 |
| scrolling | 1.00 | 1.00 | 1.00 |
| the cursor to another line | 1.05 | 1.02 | 1.04 |
| Enter and undo | 1.01 | 2.47 | 15.8 |

### The lines of the view

`view_model_lines`, three runs on 2026-12-25, after `e1aaeef`, load 2 to 5. In each cell: upstream in Node, in ns where nothing else is said, and how many times as long the port takes on the VM and on the web. "The data", "the guides" and "places" are for one line and one place. The wrapped lines are broken at 60 columns. "Many" folds each tenth line, at most 2000. The three rows of the folds were measured again the same evening, after the last change of `setHiddenAreas`, load 6 to 8, and the row of the places after `validatePosition` goes through the tree once, load 4 to 8. In that run the places took 1.40 to 1.97 times as long on the VM before the change and 1.96 to 2.16 times on the web.

| | 100 | 100000 | 100, wrapped | 100000, wrapped | 10000, Vietnamese, wrapped |
|---|---:|---:|---:|---:|---:|
| open | 12 µs, 0.10, 0.06 | 14.1 ms, 0.09, 0.04 | 111 µs, 0.26, 0.32 | 127 ms, 0.42, 0.40 | 12.1 ms, 0.24, 0.30 |
| another width |  |  | 223 µs, 0.25, 0.32 | 257 ms, 0.41, 0.38 | 25.3 ms, 0.25, 0.29 |
| a letter | 246, 1.14, 1.29 | 269, 1.02, 1.54 | 1292, 0.36, 0.54 | 1301, 0.36, 0.54 | 1397, 0.34, 0.50 |
| a new line and back | 1352, 0.52, 0.56 | 665 µs, 0.00, 0.00 | 2468, 0.63, 0.76 | 760 µs, 0.01, 0.01 | 71.3 µs, 0.04, 0.04 |
| the data of 50 lines | 82, 1.63, 0.89 | 86, 1.64, 1.03 | 83, 1.90, 0.96 | 90, 1.81, 0.98 | 97, 2.15, 0.98 |
| the guides of 50 lines | 539, 1.19, 1.04 | 112, 1.58, 1.03 | 310, 1.20, 1.15 | 95, 1.40, 1.03 | 97, 1.45, 1.01 |
| 100 places there and back | 109, 0.77, 1.44 | 127, 1.00, 1.32 | 138, 1.21, 1.56 | 159, 1.41, 1.66 | 154, 1.28, 1.49 |
| fold and unfold | 1639, 1.35, 1.17 | 770 µs, 0.02, 0.01 | 1819, 2.05, 1.28 | 1.01 ms, 0.02, 0.01 | 101 µs, 0.09, 0.05 |
| fold and unfold many | 8124, 0.95, 1.03 | 2.69 ms, 1.33, 1.14 | 8522, 1.06, 1.12 | 3.25 ms, 1.62, 1.28 | 1.07 ms, 0.89, 1.04 |
| the same folds again | 804, 1.43, 1.03 | 160 µs, 1.40, 1.21 | 761, 1.49, 1.08 | 166 µs, 1.36, 1.22 | 80.4 µs, 1.30, 1.09 |
| decorations of 50 lines, 0 in each: scroll | 350, 0.62, 0.86 | 384, 0.59, 0.86 | 458, 0.69, 0.91 | 478, 0.71, 0.93 | 496, 0.69, 0.90 |
| decorations of 50 lines, 0 in each: after an edit | 533, 0.73, 1.00 | 559, 0.70, 1.06 | 725, 0.77, 1.08 | 758, 0.76, 1.08 | 783, 0.74, 1.05 |
| decorations of 50 lines, 1 in each: scroll | 2144, 0.70, 0.76 | 2877, 0.63, 0.73 | 1422, 0.92, 0.98 | 1671, 0.81, 0.91 | 1702, 0.80, 0.90 |
| decorations of 50 lines, 1 in each: after an edit | 11.7 µs, 0.66, 0.88 | 12.4 µs, 0.63, 0.90 | 6877, 0.84, 0.96 | 7260, 0.80, 0.93 | 7214, 0.81, 0.93 |
| decorations of 50 lines, 2 in each: scroll | 3405, 0.67, 0.63 | 5284, 0.55, 0.65 | 2060, 0.88, 0.87 | 2604, 0.73, 0.79 | 2678, 0.71, 0.77 |
| decorations of 50 lines, 2 in each: after an edit | 22.5 µs, 0.65, 0.87 | 24 µs, 0.62, 0.88 | 12.7 µs, 0.85, 0.92 | 13.3 µs, 0.82, 0.91 | 13.3 µs, 0.81, 0.90 |
| decorations of 50 lines, 20 in each: scroll | 35.4 µs, 0.53, 0.56 | 49.2 µs, 0.55, 0.58 | 19.8 µs, 0.65, 0.69 | 24.6 µs, 0.58, 0.59 | 24.6 µs, 0.58, 0.61 |
| decorations of 50 lines, 20 in each: after an edit | 218 µs, 0.67, 0.89 | 228 µs, 0.64, 0.86 | 117 µs, 0.90, 0.94 | 121 µs, 0.86, 0.89 | 120 µs, 0.87, 0.89 |

**The rows with the decorations of 50 lines** are from 2026-12-26, 3 runs, load 3 to 10. A scroll by one line took 1.0 to 1.5 times as long as upstream on the VM and 0.9 to 1.4 on the web. Upstream finds the inline decorations of all 50 lines anew for each viewport. The port keeps those of the lines inside of it, so that only the first line, the last line of the text and the new line are left; for the others it goes over the decorations that the wider range has. A larger step has more new lines. With 20 in each of 100000 lines, 2 runs, as times of upstream, before and after:

| Step | VM before | VM | Web before | Web |
|---|---:|---:|---:|---:|
| 1 line | 1.28 | 0.54 | 1.07 | 0.66 |
| 10 lines | 1.03 | 0.69 | 0.96 | 0.86 |
| 25 lines | 0.88 | 0.73 | 0.86 | 1.00 |
| 45 lines | 0.77 | 0.72 | 0.78 | 1.01 |

So on the web a scroll by half a page or more takes up to 1.3 times as long as before, as long as upstream, and the read after an edit up to 1.05 times. To scroll by a line or some is what happens for each picture.

Folding sets its regions again when a pause follows an edit that added or removed lines, or when the regions are others; not for each key. Upstream's view model stops there if they are the same (`viewModelImpl.ts:598`). The port goes on, because its lines may not agree with them, so this row is what a pause costs more. Then the port also looks whether the lines agree with them, which upstream does not. With 2000 regions in 100000 lines it took 3.4 times as long as upstream at first; now the blocks count their hidden lines, and what is in order already is not sorted.

What does not grow with the file any more is a new line and a fold: upstream adds up all lines behind it. Opening is faster, because the text is not copied for lines that are not wrapped, and lines that wrap take one way through the text. A letter in lines that are not wrapped takes up to 1.1 times as long on the VM and 1.3 to 1.5 times on the web, which is up to 150 ns more. The other rows that are behind are under "Open".

### The whole view model

`view_model`, three runs on 2026-12-25, load 10 to 13. In each cell: upstream in Node, in ns where nothing else is said, and how many times as long the port takes on the VM and on the web. The view is 50 lines high, and the wrapped lines are broken at 60 columns. It has a listener for the events, and to draw is to ask for the decorations and for the lines that were not drawn yet, and to read their characters. "Many" folds each tenth line, at most 2000.

| | 100 | 100000 | 100000, wrapped | 10000, Vietnamese, wrapped |
|---|---:|---:|---:|---:|
| open | 19.7 µs, 0.19, 0.35 | 15.7 ms, 0.08, 0.11 | 133 ms, 0.38, 0.41 | 12.1 ms, 0.24, 0.41 |
| scroll by a line and draw | 1900, 2.45, 1.81 | 2670, 1.85, 1.74 | 2927, 1.86, 1.77 | 2768, 1.94, 1.90 |
| scroll far and draw | 13.8 µs, 1.05, 1.24 | 19.4 µs, 0.92, 1.27 | 20 µs, 1.13, 1.41 | 21 µs, 1.18, 1.38 |
| fold and unfold | 5466, 0.86, 1.66 | 1.15 ms, 0.01, 0.02 | 1.5 ms, 0.01, 0.02 | 155 µs, 0.05, 0.09 |
| fold and unfold many | 12.5 µs, 0.88, 1.43 | 2.97 ms, 1.05, 0.91 | 3.73 ms, 0.91, 0.85 | 1.95 ms, 0.78, 1.11 |
| the same folds again | 87, 15.26, 19.74 | 11.8 µs, 20.17, 30.29 | 11.8 µs, 20.65, 29.99 | 12.1 µs, 18.55, 29.25 |
| a letter and undo | 15.6 µs, 0.92, 1.31 | 17.4 µs, 0.81, 1.25 | 20 µs, 0.83, 1.20 | 20.3 µs, 0.74, 1.19 |
| a new line and undo | 68.4 µs, 0.32, 0.42 | 692 µs, 0.03, 0.05 | 1.35 ms, 0.02, 0.03 | 163 µs, 0.17, 0.24 |
| move | 856, 0.94, 1.81 | 899, 0.88, 1.72 | 918, 0.92, 1.73 | 934, 0.89, 1.69 |
| a letter and undo at 50 cursors | 1.63 ms, 0.21, 0.28 | 444 µs, 0.77, 1.01 | 539 µs, 0.68, 0.93 | 687 µs, 0.55, 0.73 |
| a new line and undo at 50 cursors | 3.66 ms, 0.17, 0.20 | 34.4 ms, 0.02, 0.02 | 61.7 ms, 0.01, 0.02 | 7.63 ms, 0.11, 0.13 |
| move at 50 cursors | 48.9 µs, 0.79, 1.05 | 51.5 µs, 0.78, 0.98 | 50.1 µs, 0.84, 1.04 | 51.1 µs, 0.86, 1.03 |

**What runs for each key and each picture.** Since 2026-12-26 the lines of the viewport are computed once for each place: a scroll and the drawing after it ask for them several times. One walk over the heights gives those of all these lines. A tracked range is made and moved without the way of `deltaDecorations`, and the selection of a cursor is checked once. The groups of visible lines are a list, not a generator. 3 runs on that day, load 2 to 5, before and after in turn, as times of upstream:

| 100000 lines | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| scroll by a line and draw | 2581.0 | 1.70 | 1.58 | 1.69 | 1.24 |
| scroll far and draw | 18529.7 | 0.88 | 0.84 | 1.25 | 1.19 |
| a letter and undo | 15702.2 | 0.80 | 0.71 | 1.28 | 1.17 |
| a letter and undo at 50 cursors | 373916.1 | 0.78 | 0.74 | 1.07 | 1.02 |
| move | 870.5 | 0.80 | 0.74 | 1.61 | 1.47 |
| move at 50 cursors | 47927.0 | 0.65 | 0.58 | 0.90 | 0.73 |

With 100 lines, wrapped lines and Vietnamese the gains are alike.

`lines_layout` in the same way: a scroll in plain lines from 1.21 to 1.03 on the VM and 0.91 to 0.84 on the web, with a height on every 100th line from 0.61 to 0.32 and 0.57 to 0.29, and on every 10th from 0.58 to 0.29 and 0.55 to 0.27. With 10000 lines that all have another height than the one before, measured alone, a scroll takes 3.4 µs in upstream; it went from 0.76 to 0.31 on the VM and 0.69 to 0.26 on the web. Two rows got slower on the web when all rows run one after the other: a line that comes and goes, in a file with a height on every 10th line from 1.03 to 1.52, and with heights and spaces on every 100th from 1.25 to 1.64. Each of them alone takes as long as before, 32 to 34 µs and 4.2 to 4.7. Nearly all of the first one is the loop that moves the parts behind the line, which did not change. So it seems to be how V8 compiles it after the rows before it; two other forms of the loop did not help.

### The marks of the find box

The rows of `user_actions` that search, on 2026-12-26, 3 runs, load 3 to 7, `de1668c6`: with many decorations in one pass through the tree and the search for a single letter without the regular expression. "Before" are the last columns of "Whole actions".

| | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: find the next match | 1409.9 | 0.83 | 0.71 | 0.78 | 0.61 |
| 100 lines: find a text and mark the matches | 4103.9 | 2.47 | 1.71 | 1.95 | 1.26 |
| 100000 lines: find the next match | 1762.8 | 0.80 | 0.68 | 0.76 | 0.61 |
| 100000 lines: find a text and mark the matches | 8507979.3 | 1.27 | 0.98 | 1.12 | 0.56 |
| 100000 lines with Vietnamese: find the next match | 1829.4 | 0.69 | 0.55 | 0.75 | 0.60 |
| 100000 lines with Vietnamese: find a text and mark the matches | 8400864.7 | 1.12 | 0.81 | 1.17 | 0.56 |
| a line of 100000 characters: find the next match | 723.5 | 1.14 | 0.85 | 1.25 | 1.16 |
| a line of 100000 characters: find a text and mark the matches | 791159.0 | 1.92 | 0.99 | 1.48 | 0.77 |

### The find box

The program is `find_model`: what each action in the box does to the editor, without the drawing. One action is two searches where the name has two, and one line of ten has the word. On 2026-12-31, 1 run, on the M1; the rows with "replace" and with a regular expression on an M1 Pro, load 3.

| | Upstream, ns | AOT | Web |
|---|---:|---:|---:|
| 100 lines: look for comput, then compute | 14404 | 1.28 | 1.58 |
| 100 lines: look for value, then value1 | 23739 | 0.93 | 1.44 |
| 100 lines: look for c, then co | 34446 | 1.07 | 1.42 |
| 100 lines: look for a word that is not there | 3222 | 1.87 | 1.51 |
| 100 lines: look for a regular expression | 24603 | 0.85 | 1.10 |
| 100 lines: the next match | 2874 | 0.79 | 1.33 |
| 100 lines: the match before | 2858 | 0.80 | 1.35 |
| 100 lines: a letter in the text | 49807 | 0.62 | 0.74 |
| 100 lines: replace one, undo | 76931 | 0.50 | 0.78 |
| 100 lines: replace all, undo | 365011 | 0.21 | 0.29 |
| 100000 lines: look for comput, then compute | 11202250 | 0.91 | 0.65 |
| 100000 lines: look for value, then value1 | 22662604 | 0.74 | 0.82 |
| 100000 lines: look for c, then co | 22062812 | 0.80 | 0.70 |
| 100000 lines: look for a word that is not there | 447406 | 11.16 | 0.97 |
| 100000 lines: look for a regular expression | 18504271 | 0.77 | 0.45 |
| 100000 lines: the next match | 176681 | 0.02 | 0.03 |
| 100000 lines: the match before | 219362 | 0.01 | 0.03 |
| 100000 lines: a letter in the text | 12899347 | 0.89 | 0.58 |
| 100000 lines: replace one, undo | 15227021 | 0.84 | 0.48 |
| 100000 lines: replace all, undo | 279508917 | 0.42 | 0.60 |

- **In 100 lines a search takes up to 1.9 times as long.** For two searches that is 5 µs more at most on the VM and 15 on the web. `ReplacePattern`, the marks and the list of matches are made anew for each, and on the VM each match costs a call of `RegExp`, see "Open".
- **An expression is looked for in one pass over the text,** see [model.md](model.md), "Search". Line by line, as upstream does it, it took 2.3 times as long on the VM and 1.5 times on the web in 100000 lines: there 100000 calls of `RegExp` cost 16 ms, one call for each match 3 ms.
- **An expression holds up the editor for 30 ms,** and at worst for one call of `RegExp` more, then it is searched for in another isolate, see [find.md](find.md), "An expression that takes long". In 100000 lines of code `\w+\s*=\s*\w+\(` took 840 ms at once before, `\b\w+\b.*\b\w+\b;` 2.5 s, and `(a+)+b` can take for ever. To hand over the text takes 1 ms for 3 MB and 25 ms for 100 MB after a thousand edits, and to begin and end an isolate 2 ms.
- **A word that is not there, on the VM:** 2.5 ms for a search in 2.6 MB, upstream 0.2. All of it is `RegExp`, whose time depends on the word: 1.6 ns for each character with `computers`, whose first letters are in each tenth line, 0.14 ns with `qqqq`. A search in Dart that skips by the length of the word took 0.6 ns with the first and 1.3 with the second.
- **Replace All with the faster edits of `perf/many-edits`**, tried together: 0.27 in place of 0.42 on the VM, 0.30 in place of 0.60 on the web, for 10000 matches in 100000 lines.

### Text buffer, before the change of the change buffer

2026-12-24, `text_buffer`, load 3.24 before and 3.15 after, spread up to 10%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| type 100000 characters and read | 2997.9 | 513.9 | 1584.2 | 0.17 | 0.53 |
| 100 lines: open, for each line | 92.0 | 88.5 | 92.4 | 0.96 | 1.00 |
| 100 lines: type in one place | 274.3 | 329.5 | 328.0 | 1.20 | 1.20 |
| 100 lines: type and read the line | 606.1 | 790.1 | 3238.4 | 1.30 | 5.34 |
| 100 lines: edit in scattered places | 621.6 | 721.0 | 780.8 | 1.16 | 1.26 |
| 100 lines: read all lines | 78.9 | 416.3 | 939.4 | 5.28 | 11.91 |
| 100 lines: read all characters | 222.1 | 463.5 | 1085.8 | 2.09 | 4.89 |
| 100 lines: read scattered lines | 111.3 | 417.3 | 905.6 | 3.75 | 8.14 |
| 100 lines: read the edited lines | 115.4 | 433.8 | 989.4 | 3.76 | 8.57 |
| 100 lines: read scattered characters | 250.7 | 456.6 | 1044.0 | 1.82 | 4.16 |
| 100 lines: offset to position and back | 95.7 | 111.8 | 85.2 | 1.17 | 0.89 |
| 100000 lines: open, for each line | 119.3 | 92.7 | 126.2 | 0.78 | 1.06 |
| 100000 lines: type in one place | 323.8 | 372.0 | 353.6 | 1.15 | 1.09 |
| 100000 lines: type and read the line | 699.3 | 885.9 | 3321.9 | 1.27 | 4.75 |
| 100000 lines: edit in scattered places | 910.1 | 921.1 | 842.4 | 1.01 | 0.93 |
| 100000 lines: read all lines | 33.1 | 79.5 | 50.0 | 2.40 | 1.51 |
| 100000 lines: read all characters | 120.6 | 121.8 | 137.6 | 1.01 | 1.14 |
| 100000 lines: read scattered lines | 184.7 | 149.1 | 127.5 | 0.81 | 0.69 |
| 100000 lines: read the edited lines | 182.1 | 343.1 | 364.9 | 1.88 | 2.00 |
| 100000 lines: read scattered characters | 276.0 | 188.8 | 218.3 | 0.68 | 0.79 |
| 100000 lines: offset to position and back | 243.2 | 196.8 | 180.9 | 0.81 | 0.74 |

### Text buffer

`text_buffer`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| type 100000 characters and read | 2993.1 | 356.4 | 349.4 | 0.12 | 0.12 |
| 100 lines: open, for each line | 91.9 | 86.6 | 95.5 | 0.94 | 1.04 |
| 100 lines: type in one place | 277.7 | 179.4 | 196.5 | 0.65 | 0.71 |
| 100 lines: type and read the line | 604.4 | 491.7 | 613.2 | 0.81 | 1.01 |
| 100 lines: edit in scattered places | 616.1 | 553.8 | 544.9 | 0.90 | 0.88 |
| 100 lines: read all lines | 79.4 | 306.6 | 150.6 | 3.86 | 1.90 |
| 100 lines: read all characters | 222.7 | 355.4 | 289.4 | 1.60 | 1.30 |
| 100 lines: read scattered lines | 110.8 | 312.4 | 153.4 | 2.82 | 1.38 |
| 100 lines: read the edited lines | 114.8 | 319.8 | 159.4 | 2.79 | 1.39 |
| 100 lines: read scattered characters | 250.8 | 350.2 | 285.8 | 1.40 | 1.14 |
| 100 lines: offset to position and back | 97.1 | 95.3 | 93.7 | 0.98 | 0.96 |
| 100000 lines: open, for each line | 119.2 | 90.8 | 128.1 | 0.76 | 1.07 |
| 100000 lines: type in one place | 325.7 | 224.6 | 237.5 | 0.69 | 0.73 |
| 100000 lines: type and read the line | 697.8 | 588.4 | 693.6 | 0.84 | 0.99 |
| 100000 lines: edit in scattered places | 938.9 | 693.8 | 687.8 | 0.74 | 0.73 |
| 100000 lines: read all lines | 33.3 | 52.4 | 39.5 | 1.57 | 1.19 |
| 100000 lines: read all characters | 120.1 | 92.1 | 125.9 | 0.77 | 1.05 |
| 100000 lines: read scattered lines | 184.6 | 121.9 | 106.5 | 0.66 | 0.58 |
| 100000 lines: read the edited lines | 183.3 | 295.5 | 165.4 | 1.61 | 0.90 |
| 100000 lines: read scattered characters | 273.9 | 163.4 | 196.1 | 0.60 | 0.72 |
| 100000 lines: offset to position and back | 244.2 | 171.9 | 172.1 | 0.70 | 0.70 |

### Disposables and events

`disposables`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| store with 2: add all and dispose | 35.1 | 40.3 | 34.5 | 1.15 | 0.98 |
| store with 2: delete one and add it | 26.3 | 26.6 | 28.7 | 1.01 | 1.09 |
| map with 2: set all and clear | 37.2 | 66.4 | 97.3 | 1.78 | 2.62 |
| store with 100: add all and dispose | 29.6 | 45.7 | 36.4 | 1.54 | 1.23 |
| store with 100: delete one and add it | 37.1 | 57.5 | 49.1 | 1.55 | 1.32 |
| map with 100: set all and clear | 32.9 | 65.3 | 42.0 | 1.98 | 1.28 |
| store with 10000: add all and dispose | 41.2 | 61.0 | 43.7 | 1.48 | 1.06 |
| store with 10000: delete one and add it | 75.0 | 77.7 | 64.3 | 1.04 | 0.86 |
| map with 10000: set all and clear | 61.9 | 81.5 | 41.2 | 1.32 | 0.67 |
| emitter with 1: listen and dispose | 101.4 | 80.2 | 94.2 | 0.79 | 0.93 |
| emitter with 1: fire, for each listener | 6.2 | 10.0 | 6.4 | 1.61 | 1.03 |
| emitter with 3: listen and dispose | 93.2 | 60.0 | 74.9 | 0.64 | 0.80 |
| emitter with 3: fire, for each listener | 7.8 | 12.5 | 6.5 | 1.60 | 0.83 |
| emitter with 1000: listen and dispose | 119.2 | 75.5 | 72.8 | 0.63 | 0.61 |
| emitter with 1000: fire, for each listener | 6.4 | 9.2 | 6.4 | 1.44 | 1.00 |

### Undo

`undo`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 10 elements: push | 40.7 | 69.6 | 58.4 | 1.71 | 1.43 |
| 10 elements: undo all and redo all | 70.9 | 109.8 | 89.9 | 1.55 | 1.27 |
| 10 elements: get the last one | 10.1 | 21.1 | 9.7 | 2.09 | 0.96 |
| 1000 elements: push | 35.8 | 57.9 | 49.2 | 1.62 | 1.37 |
| 1000 elements: undo all and redo all | 69.3 | 96.6 | 85.8 | 1.39 | 1.24 |
| 1000 elements: get the last one | 10.6 | 21.3 | 9.7 | 2.01 | 0.92 |
| type 10 characters into one change | 58.9 | 146.3 | 98.9 | 2.48 | 1.68 |
| type 1000 characters into one change | 63.8 | 181.6 | 107.1 | 2.85 | 1.68 |
| edit 10 scattered places in one element | 139.3 | 255.2 | 238.2 | 1.83 | 1.71 |
| edit 1000 scattered places in one element | 14648.5 | 16934.5 | 17683.5 | 1.16 | 1.21 |
| join 1000 changes with 1000 others | 57.8 | 69.8 | 76.3 | 1.21 | 1.32 |
| write 1000 changes and read them | 241.3 | 99.3 | 339.9 | 0.41 | 1.41 |

### Observables

`observables`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| deriveds of one source | 248.6 | 234.0 | 186.2 | 0.94 | 0.75 |
| chain of deriveds | 181.0 | 187.7 | 203.6 | 1.04 | 1.12 |
| sources in a transaction | 125.9 | 107.0 | 83.1 | 0.85 | 0.66 |
| autoruns of one source | 151.5 | 106.3 | 108.7 | 0.70 | 0.72 |
| deriveds observed and left | 259.1 | 263.5 | 264.9 | 1.02 | 1.02 |
| reads of a known value | 8.3 | 4.1 | 5.0 | 0.49 | 0.60 |

### Tokens

`tokens`. Breaking a line does not grow with the file: before the list with a gap, see [model.md](model.md), it took 13644 ns ahead of time and 6357 ns on the web in 10000 lines.

Measured on 2026-12-26, load 4.3 to 6.5, 2 runs in turn, together with "Tokenization", after the tokens of all lines came into blocks, see [tokens.md](tokens.md). In the same runs, before it, "set the tokens" took 0.57 and 0.60 times as long as upstream ahead of time and 0.88 on the web: each line is copied once more, 17 ns ahead of time and 13 to 22 ns on the web for 8 tokens. To type and delete a character took 1.87 and 1.65 times ahead of time before it. A whole action does not show the copy: a letter in 100000 lines takes 0.38 times as long as upstream ahead of time before and after, and 0.74 and 0.75 on the web. The first opening of 100000 lines in a new process took 59.9 ms on the web before and 59.4 after, the median of 15 runs, and to get all tokens after it 140.5 and 143.0.

A list with the tokens of other lines does not notice a wrong index, so that `LineTokens` compares it itself, which does not show. `RangeError.checkValidIndex` for the same took the VM from 0.96 to 1.51 times as long as upstream.

The longest single change in a store of 250000 lines with 10 tokens each, in µs, before and after the blocks, the second of two rounds in one run:

| | Ahead of time | Web |
|---|---:|---:|
| the first tokens of all lines | 1830 → 1100 | 7983 → 132 |
| 10000 letters in one line | 1429 → 974 | 4704 → 694 |
| all lines again after a change in line 1 | 3940 → 231 | 4303 → 281 |
| 500000 letters all over the file | 5015 → 984 | 33929 → 411 |

Ahead of time these are collections of garbage: in 3 runs with `--verbose_gc` one of 0.7 to 0.9 ms fell into the 10000 letters, whose longest step took 0.8 to 1.0 ms. Of 1000 changes, 999 take at most 12 µs.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: set the tokens | 65.2 | 54.5 | 79.2 | 0.84 | 1.21 |
| 100 lines: get the tokens and read them | 57.1 | 51.8 | 51.7 | 0.91 | 0.91 |
| 100 lines: find the token of each character | 9.2 | 6.2 | 6.6 | 0.67 | 0.72 |
| 100 lines: type and delete a character | 37.5 | 37.5 | 31.9 | 1.00 | 0.85 |
| 100 lines: break and join a line | 147.8 | 32.7 | 38.3 | 0.22 | 0.26 |
| 100 lines: write the tokens and read them | 73.8 | 75.1 | 129.4 | 1.02 | 1.75 |
| 100 lines: add the semantic tokens | 227.9 | 136.7 | 193.6 | 0.60 | 0.85 |
| 100 lines: type among semantic tokens | 4.9 | 4.8 | 5.7 | 0.97 | 1.16 |
| 10000 lines: set the tokens | 63.5 | 55.5 | 68.7 | 0.87 | 1.08 |
| 10000 lines: get the tokens and read them | 51.8 | 53.1 | 52.1 | 1.03 | 1.01 |
| 10000 lines: find the token of each character | 10.5 | 6.2 | 6.8 | 0.59 | 0.65 |
| 10000 lines: type and delete a character | 42.5 | 37.3 | 35.8 | 0.88 | 0.84 |
| 10000 lines: break and join a line | 4909.1 | 32.5 | 43.3 | 0.01 | 0.01 |
| 10000 lines: write the tokens and read them | 74.1 | 88.0 | 126.0 | 1.19 | 1.70 |
| 10000 lines: add the semantic tokens | 274.8 | 161.4 | 209.4 | 0.59 | 0.76 |
| 10000 lines: type among semantic tokens | 4.5 | 4.2 | 5.2 | 0.93 | 1.16 |

### Tokenization

`tokenization`. The tokenizer of the benchmark gives each line the same 8 tokens and takes next to no time, so that the rows show the work around a tokenizer: the states of the lines, the store of the tokens and what of them has to be made again. Each change is followed by the tokenization of what it made invalid. "Many places" are 50 in 100 lines and 1000 in the others, changed one after the other before the tokenization.

The copy of the tokens is most of "tokenize from the start", which took 0.43 to 0.46 times as long as upstream ahead of time and 0.55 to 0.71 on the web before the blocks.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: tokenize from the start, for each line | 219.0 | 131.3 | 194.9 | 0.60 | 0.89 |
| 100 lines: type and delete a character | 360.5 | 216.1 | 287.5 | 0.60 | 0.80 |
| 100 lines: break and join a line | 1029.0 | 421.7 | 552.9 | 0.41 | 0.54 |
| 100 lines: the same near the start and the end in turn | 1053.7 | 448.9 | 606.5 | 0.43 | 0.58 |
| 100 lines: type and delete in many places | 416.4 | 216.0 | 272.5 | 0.52 | 0.65 |
| 100 lines: break and join in many places | 1138.9 | 520.8 | 706.8 | 0.46 | 0.62 |
| 10000 lines: tokenize from the start, for each line | 236.8 | 126.9 | 166.1 | 0.54 | 0.70 |
| 10000 lines: type and delete a character | 376.5 | 215.5 | 284.8 | 0.57 | 0.76 |
| 10000 lines: break and join a line | 11394.1 | 412.6 | 495.6 | 0.04 | 0.04 |
| 10000 lines: the same near the start and the end in turn | 11398.0 | 2497.4 | 2781.1 | 0.22 | 0.24 |
| 10000 lines: type and delete in many places | 1979.1 | 210.5 | 274.9 | 0.11 | 0.14 |
| 10000 lines: break and join in many places | 15648.2 | 1733.2 | 1322.8 | 0.11 | 0.08 |
| 100000 lines: tokenize from the start, for each line | 402.4 | 183.8 | 277.4 | 0.46 | 0.69 |
| 100000 lines: type and delete a character | 385.8 | 216.3 | 300.5 | 0.56 | 0.78 |
| 100000 lines: break and join a line | 119703.1 | 416.1 | 503.8 | 0.00 | 0.00 |
| 100000 lines: the same near the start and the end in turn | 182238.4 | 34642.6 | 36013.1 | 0.19 | 0.20 |
| 100000 lines: type and delete in many places | 2142.1 | 222.2 | 309.6 | 0.10 | 0.14 |
| 100000 lines: break and join in many places | 165751.0 | 1909.9 | 1520.5 | 0.01 | 0.01 |

### Brackets

`bracket_pairs`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: read the tokens | 81.5 | 30.6 | 22.1 | 0.38 | 0.27 |
| 100 lines: parse tokens | 22.4 | 21.6 | 24.0 | 0.96 | 1.07 |
| 100 lines: parse after typing | 3567.9 | 3127.5 | 3288.7 | 0.88 | 0.92 |
| 10000 lines: read the tokens | 83.0 | 30.8 | 25.7 | 0.37 | 0.31 |
| 10000 lines: parse tokens | 33.5 | 21.8 | 25.7 | 0.65 | 0.77 |
| 10000 lines: parse after typing | 6301.7 | 5260.5 | 6129.5 | 0.83 | 0.97 |

### Brackets and guides of a text model

`brackets_and_guides`. The window has 50 lines.

Measured on 2026-12-25, load 2.4 to 3.2, after the walk through the tree of brackets needs less work and a range is put into its place with fewer ways down the piece tree. In the same run, with `1c8368d` from before both, the brackets of 50 lines took 1.45 to 1.69 times as long as upstream on the web and 0.71 to 0.87 on the VM, their colors at once 1.09 to 1.15 and 0.46 to 0.49, the pairs 1.48 to 1.78 and 0.81 to 1.06, and to match a bracket 1.53 to 1.89 and 0.93 to 1.24. What made the difference on the web: no hash table for each question, no casts, a bracket whose range comes from one place instead of two, and texts that are not visited.

The guides of the indentation on the web took 1.02 to 1.11 times as long in the state between the two changes, and 1.18 to 1.28 before and after. That is 0.4 µs for 50 lines. The cause is not known; neither change is in the code of these guides.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: make the tree without tokens, for each line | 303.9 | 331.2 | 257.6 | 1.09 | 0.85 |
| 100 lines: make the tree with tokens, for each line | 676.7 | 377.2 | 365.5 | 0.56 | 0.54 |
| 100 lines: type and delete a character | 12913.5 | 970.9 | 1173.2 | 0.08 | 0.09 |
| 100 lines: type, delete and read the brackets | 35061.6 | 11035.8 | 13966.3 | 0.31 | 0.40 |
| 100 lines: the brackets of 50 lines | 10693.7 | 4957.2 | 7287.9 | 0.46 | 0.68 |
| 100 lines: the pairs of 50 lines | 8246.3 | 4852.0 | 8231.3 | 0.59 | 1.00 |
| 100 lines: match a bracket | 1008.7 | 1017.6 | 1396.6 | 1.01 | 1.38 |
| 100 lines: the brackets around a position | 1076.7 | 772.4 | 1203.0 | 0.72 | 1.12 |
| 100 lines: the next and the last bracket | 1165.9 | 617.5 | 707.5 | 0.53 | 0.61 |
| 100 lines: the guides of the indentation of 50 lines | 2456.6 | 3071.5 | 3144.2 | 1.25 | 1.28 |
| 100 lines: the active guide of the indentation | 433.1 | 660.8 | 605.5 | 1.53 | 1.40 |
| 100 lines: the guides of the brackets of 50 lines | 25437.9 | 23414.8 | 22511.9 | 0.92 | 0.88 |
| 100 lines: match a bracket without a tree, for each line | 193.8 | 676.0 | 235.1 | 3.49 | 1.21 |
| 100 lines: the brackets around, without a tree | 724.7 | 3948.3 | 3645.8 | 5.45 | 5.03 |
| 10000 lines: make the tree without tokens, for each line | 314.0 | 297.2 | 205.0 | 0.95 | 0.65 |
| 10000 lines: make the tree with tokens, for each line | 743.8 | 328.3 | 338.0 | 0.44 | 0.45 |
| 10000 lines: type and delete a character | 9787.0 | 955.7 | 1300.5 | 0.10 | 0.13 |
| 10000 lines: type, delete and read the brackets | 39585.6 | 13387.4 | 18712.2 | 0.34 | 0.47 |
| 10000 lines: the brackets of 50 lines | 12916.4 | 4982.0 | 8070.1 | 0.39 | 0.62 |
| 10000 lines: the pairs of 50 lines | 10520.2 | 4943.1 | 8420.6 | 0.47 | 0.80 |
| 10000 lines: match a bracket | 1447.3 | 1141.8 | 1755.1 | 0.79 | 1.21 |
| 10000 lines: the brackets around a position | 1523.5 | 898.2 | 1497.8 | 0.59 | 0.98 |
| 10000 lines: the next and the last bracket | 1664.4 | 788.2 | 922.4 | 0.47 | 0.55 |
| 10000 lines: the guides of the indentation of 50 lines | 2675.7 | 3071.0 | 3164.3 | 1.15 | 1.18 |
| 10000 lines: the active guide of the indentation | 455.1 | 656.4 | 612.3 | 1.44 | 1.35 |
| 10000 lines: the guides of the brackets of 50 lines | 27728.0 | 23555.1 | 23241.7 | 0.85 | 0.84 |
| 10000 lines: match a bracket without a tree, for each line | 202.3 | 690.8 | 251.2 | 3.41 | 1.24 |
| 10000 lines: the brackets around, without a tree | 781.9 | 3923.2 | 3687.3 | 5.02 | 4.72 |
| 100000 lines: make the tree without tokens, for each line | 403.0 | 350.1 | 296.4 | 0.87 | 0.74 |
| 100000 lines: make the tree with tokens, for each line | 865.0 | 435.0 | 403.4 | 0.50 | 0.47 |
| 100000 lines: type and delete a character | 8841.3 | 959.7 | 1330.8 | 0.11 | 0.15 |
| 100000 lines: type, delete and read the brackets | 28832.2 | 13398.2 | 18663.1 | 0.46 | 0.65 |
| 100000 lines: the brackets of 50 lines | 12971.8 | 4977.6 | 8175.4 | 0.38 | 0.63 |
| 100000 lines: the pairs of 50 lines | 10994.8 | 4959.4 | 8675.7 | 0.45 | 0.79 |
| 100000 lines: match a bracket | 1571.5 | 1150.7 | 1898.6 | 0.73 | 1.21 |
| 100000 lines: the brackets around a position | 1663.3 | 908.7 | 1627.8 | 0.55 | 0.98 |
| 100000 lines: the next and the last bracket | 1830.6 | 748.1 | 897.9 | 0.41 | 0.49 |
| 100000 lines: the guides of the indentation of 50 lines | 2688.9 | 3057.4 | 3173.9 | 1.14 | 1.18 |
| 100000 lines: the active guide of the indentation | 464.0 | 655.5 | 613.2 | 1.41 | 1.32 |
| 100000 lines: the guides of the brackets of 50 lines | 28379.0 | 23600.2 | 23646.2 | 0.83 | 0.83 |
| 100000 lines: match a bracket without a tree, for each line | 205.9 | 694.5 | 249.6 | 3.37 | 1.21 |
| 100000 lines: the brackets around, without a tree | 798.5 | 3918.5 | 3681.5 | 4.91 | 4.61 |

The colors of the brackets of 50 lines. A view asks for all that it shows at once; a hover, the light bulb and the inlay hints ask for a single line.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: at once | 21526.0 | 6428.0 | 11689.9 | 0.30 | 0.54 |
| 100 lines: line by line | 61275.2 | 27637.3 | 52816.7 | 0.45 | 0.86 |
| 10000 lines: at once | 22688.1 | 6422.1 | 12024.7 | 0.28 | 0.53 |
| 10000 lines: line by line | 78279.9 | 30381.5 | 60951.1 | 0.39 | 0.78 |
| 100000 lines: at once | 23129.8 | 6436.3 | 12181.4 | 0.28 | 0.53 |
| 100000 lines: line by line | 84897.1 | 30913.4 | 65420.1 | 0.36 | 0.77 |

Before, each line asked three times whether the text is short enough for a tree, which reads the length of the whole text. Line by line that took 1.27 to 1.50 times as long as upstream on the web, and 0.60 to 0.78 on the VM. Now it asks once, and a second time only after the text has changed.

### Decorations

`interval_tree`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 decorations: insert, resolve and delete | 52.9 | 64.5 | 65.4 | 1.22 | 1.24 |
| 100 decorations: type and delete a character | 229.7 | 173.4 | 145.7 | 0.75 | 0.63 |
| 100 decorations: search 1000 characters | 426.1 | 336.6 | 267.0 | 0.79 | 0.63 |
| 100 decorations: get all | 9.2 | 7.2 | 6.2 | 0.78 | 0.67 |
| 30000 decorations: insert, resolve and delete | 220.3 | 269.0 | 278.9 | 1.22 | 1.27 |
| 30000 decorations: type and delete a character | 405.4 | 286.1 | 264.0 | 0.71 | 0.65 |
| 30000 decorations: search 1000 characters | 844.3 | 506.4 | 426.5 | 0.60 | 0.51 |
| 30000 decorations: get all | 10.9 | 11.9 | 8.0 | 1.09 | 0.73 |

**With less memory for each decoration,** see "Memory", on 2026-12-26 on another Mac, an M1, so not to compare with the table above. 7 runs before and after in turn, in times of upstream. The last row on the web is from 21 runs, because it varies by 8%:

| | AOT, before | AOT, now | Web, before | Web, now |
|---|---:|---:|---:|---:|
| 30000 decorations: insert, resolve and delete | 1.13 | 1.12 | 1.18 | 1.18 |
| 30000 decorations: type and delete a character | 0.70 | 0.71 | 0.60 | 0.62 |
| 30000 decorations: search 1000 characters | 0.68 | 0.67 | 0.57 | 0.56 |
| 30000 decorations: search with filters | 0.64 | 0.64 | 0.57 | 0.57 |
| 10000 lines: replace all decorations | 0.55 | 0.54 | 0.41 | 0.39 |
| 10000 lines: type among 1000 decorations and read 50 lines | 0.69 | 0.69 | 0.53 | 0.52 |
| 10000 lines: type among all decorations and read 50 lines | 0.70 | 0.70 | 0.53 | 0.52 |

To type in the tree alone takes 4% longer on the web, 10 ns for each edit with 30000 decorations and 6 ns with 100: a node near the edit has to go to its options. Typing in the text model does not show it.

**Many decorations in one pass.** Since 2026-12-26 `deltaDecorations` changes the trees at the end and in one pass, when at least 100 decorations go and come and at least 3 for each one that stays, see [model.md](model.md). One that is replaced counts twice. "Find a text and mark the matches" of `user_actions`, 3 runs on 2026-12-26, load 5 to 9, before and after in turn, as times of upstream:

| | Upstream, ns | AOT before | AOT | Web before | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 10 matches, one by one as before | 4215.1 | 1.87 | 1.86 | 1.44 | 1.45 |
| 100000 lines, 10000 matches | 8772645.8 | 1.30 | 1.15 | 1.03 | 0.74 |
| 100000 lines with Vietnamese | 8897927.0 | 1.11 | 0.95 | 1.11 | 0.77 |
| a line of 100000 characters | 809087.8 | 1.35 | 1.07 | 1.35 | 0.79 |

A letter beside marked matches takes as long as before, 0.39 times as long as upstream on the VM and 0.76 on the web.

Where the gain begins, with one pass for all of these. The condition leaves out all that are slower on the VM but one: 100 others with 150 marks. Fewer than 100 changes go one by one because there is little to gain, 3 µs at most. "Others" stay, "marks" are replaced by as many, or come and go again. How many times as long as one by one, medians of 3 runs with the first form of the change, which did not yet let anybody read the trees in between:

| Others | Marks | AOT, replace | AOT, come and go | Web, replace | Web, come and go |
|---:|---:|---:|---:|---:|---:|
| 0 | 10 | 0.95 | 1.04 | 0.92 | 1.09 |
| 0 | 50 | 0.73 | 0.84 | 0.64 | 0.88 |
| 0 | 10000 | 0.52 | 0.74 | 0.41 | 0.76 |
| 100 | 100 | 1.25 | 1.17 | 1.15 | 1.05 |
| 100 | 150 | 1.08 | 1.04 | 0.90 | 0.92 |
| 100 | 400 | 0.88 | 0.85 | 0.72 | 0.89 |
| 1000 | 1000 | 1.01 | 1.08 | 0.81 | 0.91 |
| 1000 | 1500 | 0.87 | 0.95 | 0.63 | 0.89 |
| 1000 | 4000 | 0.78 | 0.82 | 0.57 | 0.80 |
| 10000 | 1000 | 2.63 | 2.75 | 1.89 | 1.70 |
| 10000 | 10000 | 1.08 | 1.11 | 0.80 | 1.00 |
| 100000 | 10000 | 3.25 | 4.02 | 2.38 | 3.01 |

### The comparison of two texts

`diff` on 2026-12-26 with a load of 2 to 4, and `diff_algorithms` on 2026-12-25 with 1 to 2, its rows `lcs` on 2026-12-26, three runs on an Apple M1, medians. A diff ignores the whitespace, as the setting does.

The default diff in µs, against the wasm of `@vscode/diff` in Node. A web worker of VS Code runs the same wasm.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1% changed | 156 | 83.9 | 97.0 | 0.54 | 0.62 |
| 100 lines, 20% changed | 305 | 233 | 261 | 0.77 | 0.86 |
| 1000 lines, 1% changed | 842 | 310 | 325 | 0.37 | 0.39 |
| 1000 lines, 20% changed | 2947 | 2628 | 2955 | 0.89 | 1.00 |
| 10000 lines, 1% changed | 8975 | 3745 | 3855 | 0.42 | 0.43 |
| 10000 lines, 20% changed | 48945 | 42837 | 48287 | 0.88 | 0.99 |
| 50000 lines, 1% changed | 45722 | 19856 | 22161 | 0.43 | 0.48 |
| 1000 Vietnamese lines, 5% changed | 1163 | 606 | 729 | 0.52 | 0.63 |
| a line of 13000 characters, 40 words changed | 525 | 529 | 793 | 1.01 | 1.51 |
| 300 lines, all different | 531677 | 504789 | 573427 | 0.95 | 1.08 |
| 5000 lines, 400 moved | 5333 | 3458 | 4608 | 0.65 | 0.86 |

The diff `advanced` in µs, against upstream's `DefaultLinesDiffComputer`. It is faster than the wasm where little has changed in a large file, so that both are the measure. The default diff of the port is faster than the faster one of the two in each row where 1 or 5% changed.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1% changed | 179 | 74.9 | 85.2 | 0.42 | 0.48 |
| 100 lines, 20% changed | 546 | 209 | 235 | 0.38 | 0.43 |
| 1000 lines, 1% changed | 522 | 302 | 324 | 0.58 | 0.62 |
| 1000 lines, 20% changed | 6281 | 2389 | 2698 | 0.38 | 0.43 |
| 10000 lines, 1% changed | 7047 | 3684 | 3778 | 0.52 | 0.54 |
| 10000 lines, 20% changed | 117838 | 40496 | 45702 | 0.34 | 0.39 |
| 50000 lines, 1% changed | 38323 | 19755 | 21194 | 0.52 | 0.55 |
| 1000 Vietnamese lines, 5% changed | 1134 | 563 | 689 | 0.50 | 0.61 |
| a line of 13000 characters, 40 words changed | 7116 | 527 | 787 | 0.07 | 0.11 |
| 300 lines, all different | 1487853 | 449810 | 509652 | 0.30 | 0.34 |
| 5000 lines, 400 moved | 8296 | 3417 | 4601 | 0.41 | 0.55 |

The diff `legacy` in µs, against upstream's `LegacyLinesDiffComputer`. In the last row whitespace is not ignored:

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1% changed | 44 | 24 | 32 | 0.55 | 0.72 |
| 100 lines, 20% changed | 183 | 111 | 149 | 0.60 | 0.81 |
| 1000 lines, 1% changed | 312 | 163 | 205 | 0.52 | 0.66 |
| 1000 lines, 20% changed | 2333 | 1432 | 2272 | 0.61 | 0.97 |
| 10000 lines, 1% changed | 3379 | 2176 | 2495 | 0.64 | 0.74 |
| 10000 lines, 20% changed | 55704 | 34173 | 46674 | 0.61 | 0.84 |
| 50000 lines, 1% changed | 18220 | 12905 | 15204 | 0.71 | 0.83 |
| 1000 Vietnamese lines, 5% changed | 476 | 341 | 430 | 0.72 | 0.90 |
| a line of 13000 characters, 40 words changed | 756 | 494 | 914 | 0.65 | 1.21 |
| 300 lines, all different | 989 | 621 | 816 | 0.63 | 0.82 |
| 5000 lines, 400 moved | 3148 | 1819 | 2355 | 0.58 | 0.75 |
| 5000 lines, all indented | 1949 | 1851 | 2219 | 0.95 | 1.14 |

The algorithms alone, ns:

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| myers: 100 of 100000 changed | 200459 | 263772 | 296909 | 1.32 | 1.48 |
| myers: 100 of 5000 changed | 127789 | 53794 | 61476 | 0.42 | 0.48 |
| myers: 1000 of 5000 changed | 11108347 | 3374889 | 4064250 | 0.30 | 0.37 |
| myers: 3000 characters, 600 changed | 4465298 | 1423046 | 1679889 | 0.32 | 0.38 |
| myers: 100 characters, 10 changed | 2786 | 1470 | 1974 | 0.53 | 0.71 |
| myers: 4000 characters, all different | 282051833 | 58257000 | 67389000 | 0.21 | 0.24 |
| dynamic: 800 lines, 40 changed | 9031281 | 1773588 | 1284956 | 0.20 | 0.14 |
| dynamic: 200 characters, 20 changed | 584695 | 126953 | 92981 | 0.22 | 0.16 |
| dynamic: 20 characters, 2 changed | 3984 | 1360 | 1401 | 0.34 | 0.35 |
| fragments: compare 100 with 100 | 125 | 96 | 111 | 0.77 | 0.89 |
| lcs: 100 of 100000 changed | 276543 | 172741 | 227406 | 0.62 | 0.82 |
| lcs: 1000 of 5000 changed | 3927026 | 2683333 | 3071600 | 0.68 | 0.78 |
| lcs: 3000 characters, 600 changed | 1428744 | 1090107 | 1197115 | 0.76 | 0.84 |
| lcs: 100 characters, 10 changed | 2410 | 1223 | 2021 | 0.51 | 0.84 |
| lcs: 4000 characters, 4000 changed | 74719792 | 72074000 | 91967000 | 0.96 | 1.23 |
| lcs: 20 lines of text | 1613 | 1088 | 1324 | 0.67 | 0.82 |

### Text model

`text_model`. What types starts with a new model after a fixed number of rounds, because upstream needs more for each character the more was typed before. Upstream also has its parts for tokens and brackets, which do little for a text without a language. "Among Vietnamese" types ASCII in a file with Vietnamese comments. The input method puts every second character in the place of the one before, `ê` in that of `e`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: type 100 characters and undo them | 1059.5 | 768.2 | 910.2 | 0.73 | 0.86 |
| 100 lines: type 100 characters among Vietnamese and undo | 1066.3 | 766.8 | 894.5 | 0.72 | 0.84 |
| 100 lines: type 100 Vietnamese characters and undo | 1295.1 | 787.8 | 918.6 | 0.61 | 0.71 |
| 100 lines: type with an input method 100 times and undo | 2124.3 | 1503.8 | 1775.6 | 0.71 | 0.84 |
| 100 lines: edit in 100 places at once | 1021.3 | 948.2 | 914.0 | 0.93 | 0.89 |
| 100 lines: word at a position | 392.3 | 1230.9 | 413.3 | 3.14 | 1.05 |
| 100 lines: find a text, for each line | 102.3 | 307.8 | 110.1 | 3.01 | 1.08 |
| 100 lines: find a text, with the case, for each line | 121.4 | 306.0 | 121.7 | 2.52 | 1.00 |
| 100 lines: find a text that is not there, for each line | 11.2 | 13.5 | 14.0 | 1.21 | 1.25 |
| 100 lines: find a whole word, for each line | 140.1 | 238.4 | 125.9 | 1.70 | 0.90 |
| 100 lines: find `\bvalue\d+\b`, for each line | 101.0 | 417.0 | 147.6 | 4.13 | 1.46 |
| 100 lines: find `compute\(\d+`, for each line | 99.7 | 389.7 | 146.4 | 3.91 | 1.47 |
| 100 lines: find `"[^"]*"`, for each line | 103.2 | 760.5 | 150.6 | 7.37 | 1.46 |
| 100 lines: find `[a-z]+Q`, for each line | 279.0 | 3026.6 | 305.5 | 10.85 | 1.09 |
| 100 lines: find `;\n\s+const`, for each line | 176.7 | 295.7 | 156.3 | 1.67 | 0.88 |
| 100 lines: find the next match | 966.4 | 1048.3 | 743.1 | 1.08 | 0.77 |
| 100 lines: replace all decorations | 208.3 | 283.9 | 256.1 | 1.36 | 1.23 |
| 100 lines: type and replace all decorations | 226.6 | 297.1 | 248.3 | 1.31 | 1.10 |
| 100 lines: decorations of a line | 429.9 | 182.3 | 262.6 | 0.42 | 0.61 |
| 100 lines: type among 1000 decorations and read 50 lines | 9238.0 | 8317.0 | 6821.2 | 0.90 | 0.74 |
| 10000 lines: type 100 characters and undo them | 1197.8 | 748.5 | 906.1 | 0.62 | 0.76 |
| 10000 lines: type 100 characters among Vietnamese and undo | 1249.8 | 748.0 | 916.3 | 0.60 | 0.73 |
| 10000 lines: type 100 Vietnamese characters and undo | 1498.4 | 771.4 | 946.4 | 0.51 | 0.63 |
| 10000 lines: type with an input method 100 times and undo | 2402.9 | 1489.7 | 1803.1 | 0.62 | 0.75 |
| 10000 lines: edit in 100 places at once | 1202.7 | 964.2 | 996.7 | 0.80 | 0.83 |
| 10000 lines: word at a position | 401.1 | 1254.4 | 435.5 | 3.13 | 1.09 |
| 10000 lines: find a text, for each line | 193.7 | 374.3 | 137.7 | 1.93 | 0.71 |
| 10000 lines: find a text, with the case, for each line | 204.6 | 372.8 | 148.0 | 1.82 | 0.72 |
| 10000 lines: find a text that is not there, for each line | 7.8 | 8.0 | 7.5 | 1.03 | 0.96 |
| 10000 lines: find a whole word, for each line | 213.9 | 296.9 | 155.2 | 1.39 | 0.73 |
| 10000 lines: find `\bvalue\d+\b`, for each line | 104.7 | 440.6 | 156.8 | 4.21 | 1.50 |
| 10000 lines: find `compute\(\d+`, for each line | 103.7 | 423.0 | 155.9 | 4.08 | 1.50 |
| 10000 lines: find `"[^"]*"`, for each line | 105.8 | 774.5 | 158.3 | 7.32 | 1.50 |
| 10000 lines: find `[a-z]+Q`, for each line | 277.4 | 3104.1 | 303.1 | 11.19 | 1.09 |
| 10000 lines: find `;\n\s+const`, for each line | 345.8 | 362.1 | 222.7 | 1.05 | 0.64 |
| 10000 lines: find the next match | 1271.7 | 1228.6 | 832.0 | 0.97 | 0.65 |
| 10000 lines: replace all decorations | 293.4 | 356.1 | 341.2 | 1.21 | 1.16 |
| 10000 lines: type and replace all decorations | 306.5 | 368.9 | 357.0 | 1.20 | 1.16 |
| 10000 lines: decorations of a line | 635.0 | 259.7 | 413.4 | 0.41 | 0.65 |
| 10000 lines: type among 1000 decorations and read 50 lines | 16757.4 | 11069.3 | 9285.9 | 0.66 | 0.55 |

### Search in the piece tree

2026-12-24, `piece_tree_search`, new code first and then that of `0b2bef0`, load 2.30 before, 3.40 between and 2.66 after, spread up to 11%. "Many pieces" are 1000 edits. A search without regard to case takes as long as one for a text, and for all matches 100 and 100000 lines give the same picture as 10000.

| | Upstream | AOT before | AOT | Web before | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|---:|---:|
| 100 lines, one piece: next match of a text | 274.1 | 1404.6 | 890.9 | 329.1 | 334.9 | 3.25 | 1.22 |
| 100 lines, one piece: next match of a whole word | 293.1 | 1314.6 | 809.1 | 265.6 | 311.9 | 2.76 | 1.06 |
| 100 lines, one piece: next match of an expression | 254.8 | 1412.9 | 1486.9 | 309.1 | 314.4 | 5.84 | 1.23 |
| 100 lines, many pieces: next match of a text | 802.6 | 1175.1 | 1175.2 | 897.7 | 902.1 | 1.46 | 1.12 |
| 100 lines, many pieces: next match of a whole word | 820.0 | 1183.2 | 1185.5 | 907.3 | 908.4 | 1.45 | 1.11 |
| 100 lines, many pieces: next match of an expression | 751.2 | 1357.6 | 1359.6 | 879.5 | 886.6 | 1.81 | 1.18 |
| 10000 lines, one piece: next match of a text | 503.4 | 36456.7 | 1002.1 | 338.6 | 378.4 | 1.99 | 0.75 |
| 10000 lines, one piece: next match of a whole word | 520.6 | 37081.1 | 948.8 | 331.6 | 369.9 | 1.82 | 0.71 |
| 10000 lines, one piece: next match of an expression | 486.0 | 37998.8 | 36958.9 | 327.1 | 370.8 | 76.05 | 0.76 |
| 10000 lines, one piece: all matches of a text, for each line | 224.8 | 392.3 | 392.4 | 151.3 | 151.1 | 1.75 | 0.67 |
| 10000 lines, one piece: all matches of a rare text, for each line | 24.2 | 91.1 | 91.8 | 24.2 | 24.2 | 3.79 | 1.00 |
| 10000 lines, one piece: all matches of a text that is not there, for each line | 26.8 | 28.8 | 28.8 | 26.8 | 26.9 | 1.07 | 1.00 |
| 10000 lines, one piece: all matches of a text from line 2, for each line | 224.6 | 405.4 | 404.4 | 154.3 | 153.2 | 1.80 | 0.68 |
| 10000 lines, one piece: all matches of a text that is not there from line 2, for each line | 26.9 | 34.3 | 44.3 | 26.8 | 26.7 | 1.65 | 0.99 |
| 10000 lines, many pieces: next match of a text | 423.7 | 844.2 | 859.7 | 443.6 | 478.4 | 2.03 | 1.13 |
| 10000 lines, many pieces: next match of a whole word | 432.7 | 803.5 | 815.3 | 435.9 | 469.1 | 1.88 | 1.08 |
| 10000 lines, many pieces: next match of an expression | 416.1 | 883.4 | 942.6 | 453.1 | 483.7 | 2.27 | 1.16 |
| 10000 lines, many pieces: all matches of a text, for each line | 188.8 | 411.3 | 415.2 | 172.8 | 176.4 | 2.20 | 0.93 |
| 10000 lines, many pieces: all matches of a rare text, for each line | 62.1 | 171.6 | 178.5 | 66.4 | 67.5 | 2.87 | 1.09 |
| 10000 lines, many pieces: all matches of a text that is not there, for each line | 57.0 | 114.1 | 119.6 | 61.0 | 61.3 | 2.10 | 1.08 |
| 10000 lines, many pieces: all matches of a text from line 2, for each line | 190.2 | 411.1 | 415.0 | 173.2 | 176.6 | 2.18 | 0.93 |
| 10000 lines, many pieces: all matches of a text that is not there from line 2, for each line | 56.8 | 113.7 | 119.6 | 61.0 | 61.4 | 2.11 | 1.08 |
| 100000 lines, one piece: next match of a text | 579.5 | 250225.0 | 1058.1 | 357.2 | 394.5 | 1.83 | 0.68 |
| 100000 lines, one piece: next match of a whole word | 593.7 | 249230.0 | 963.7 | 354.2 | 385.5 | 1.62 | 0.65 |
| 100000 lines, one piece: next match of an expression | 558.9 | 245095.0 | 250540.0 | 349.2 | 387.8 | 448.27 | 0.69 |
| 100000 lines, many pieces: next match of a text | 507.9 | 2656.8 | 1052.5 | 464.7 | 497.5 | 2.07 | 0.98 |
| 100000 lines, many pieces: next match of a whole word | 517.1 | 2558.1 | 957.9 | 454.6 | 482.8 | 1.85 | 0.93 |
| 100000 lines, many pieces: next match of an expression | 496.5 | 2668.9 | 2729.2 | 455.1 | 492.2 | 5.50 | 0.99 |

The price is up to 5% for all matches, and more in one case: a text that is not there, searched for from the second line of a piece on the VM, takes 1.29 times as long as before in 10000 lines, 1.16 in 100 and 1.03 in 100000. On the web the next match takes up to 17% longer than before, and in the large files 0.65 to 1.16 times as long as upstream.

### Cursors

`cursor`. The nanoseconds are for one cursor.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| read 4 options | 1.4 | 2.4 | 1.9 | 1.71 | 1.36 |
| 2000 lines and 1 cursor: right and left | 705.1 | 556.3 | 467.8 | 0.79 | 0.66 |
| 2000 lines and 1 cursor: select right and left | 702.3 | 704.6 | 545.1 | 1.00 | 0.78 |
| 2000 lines and 1 cursor: down and up | 1181.7 | 1217.9 | 1018.4 | 1.03 | 0.86 |
| 2000 lines and 1 cursor: a word right and left | 618.8 | 461.1 | 416.9 | 0.75 | 0.67 |
| 2000 lines and 1000 cursors: right and left | 922.9 | 782.1 | 644.7 | 0.85 | 0.70 |
| 2000 lines and 1000 cursors: select right and left | 915.5 | 915.6 | 742.4 | 1.00 | 0.81 |
| 2000 lines and 1000 cursors: down and up | 1313.0 | 1274.8 | 1129.1 | 0.97 | 0.86 |
| 2000 lines and 1000 cursors: a word right and left | 757.3 | 688.0 | 601.4 | 0.91 | 0.79 |
| 2000 lines and 1000 cursors: set and merge as many equal ones | 5517.2 | 1723.0 | 2079.8 | 0.31 | 0.38 |
| 2000 lines and 1000 cursors: select columns in as many lines | 883.0 | 981.5 | 962.1 | 1.11 | 1.09 |
| 100000 lines and 1 cursor: right and left | 736.0 | 553.2 | 507.7 | 0.75 | 0.69 |
| 100000 lines and 1 cursor: select right and left | 722.4 | 695.9 | 608.2 | 0.96 | 0.84 |
| 100000 lines and 1 cursor: down and up | 1201.5 | 1199.1 | 1068.8 | 1.00 | 0.89 |
| 100000 lines and 1 cursor: a word right and left | 636.2 | 459.2 | 447.3 | 0.72 | 0.70 |
| 100000 lines and 1000 cursors: right and left | 905.7 | 777.6 | 662.6 | 0.86 | 0.73 |
| 100000 lines and 1000 cursors: select right and left | 900.1 | 912.8 | 763.9 | 1.01 | 0.85 |
| 100000 lines and 1000 cursors: down and up | 1355.1 | 1349.0 | 1176.0 | 1.00 | 0.87 |
| 100000 lines and 1000 cursors: a word right and left | 760.9 | 703.9 | 635.1 | 0.93 | 0.83 |
| 100000 lines and 1000 cursors: set and merge as many equal ones | 5507.1 | 1705.4 | 2140.1 | 0.31 | 0.39 |
| 100000 lines and 1000 cursors: select columns in as many lines | 883.5 | 985.5 | 959.4 | 1.12 | 1.09 |

Measured again on 2026-12-25 with load 2.5 to 5.2, after a range is put into its place with two ways down the piece tree instead of six. In the same run, with the state before, to select took 1.19 to 1.24 times as long as upstream on the VM and 0.95 to 1.00 on the web, and down and up 1.06 to 1.13 and 0.92 to 0.96. To type and delete with 1000 cursors takes as long as before.

Before, each key sorted the cursors to merge them, 75 ns for each of 1000. When they are in order and apart that is now seen in one pass, 4 ns. Upstream always sorts.

A cursor without a selection is now converted between the text and the view once, and not three times for its position and the two equal ends of its selection. To move right and left took 1.48 times as long as upstream on the VM and 1.14 on the web before that, and down and up 1.41 and 1.20. The table of the word separators is found at once when it is that of the last time: by words it was 1.61 and 1.59.

The rows to the right and left are from before `validatePosition` goes through the tree of the text once, not twice. Both states measured in turn on 2026-12-25, 3 runs, load 12 to 28: to move takes 20 to 23% less on the VM and 14 to 16% less on the web, to select 22 to 34% and 18 to 22%, and by words 10 to 19% and 3 to 14%.

### Typing

`typing`. The nanoseconds are for one key and one cursor, with its new text, the new cursor, the tokens of its line, and its part of taking everything back.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: type a letter | 13289.7 | 5307.7 | 5791.9 | 0.40 | 0.44 |
| 100 lines, 1 cursor: type a bracket | 27607.0 | 14042.7 | 22643.4 | 0.51 | 0.82 |
| 100 lines, 1 cursor: Enter and a letter | 59194.2 | 15303.2 | 14020.4 | 0.26 | 0.24 |
| 100000 lines, 1 cursor: type a letter | 13840.4 | 5399.4 | 5816.9 | 0.39 | 0.42 |
| 100000 lines, 1 cursor: type a bracket | 32292.5 | 17041.2 | 29679.5 | 0.53 | 0.92 |
| 100000 lines, 1 cursor: Enter and a letter | 277767.6 | 15510.4 | 14028.5 | 0.06 | 0.05 |
| 100000 lines, 1000 cursors: type a letter | 8818.1 | 4168.3 | 5102.9 | 0.47 | 0.58 |
| 100000 lines, 1000 cursors: type a bracket | 16704.9 | 10611.0 | 14241.0 | 0.64 | 0.85 |
| 100000 lines, 1000 cursors: Enter and a letter | 204679.3 | 12026.3 | 14147.8 | 0.06 | 0.07 |
| lines of 2000 characters, 1 cursor: type a letter | 78852.1 | 71395.2 | 23584.1 | 0.91 | 0.30 |
| lines of 2000 characters, 1 cursor: type a bracket | 157247.4 | 112613.6 | 60188.1 | 0.72 | 0.38 |
| lines of 2000 characters, 1 cursor: Enter and a letter | 85894.3 | 216200.0 | 35178.9 | 2.52 | 0.41 |

With a language that has no rules for the indentation, the part of Enter that looks for an open bracket took 296 µs in a line of 18000 characters, and now takes 8: it looks from the end of the line and not with an expression from its start.

Before, each key made the expression that finds the brackets of the language again, as upstream does. Now each language makes it once. In the run before that, a letter with 1 cursor took 0.60 times as long as upstream ahead of time and 0.76 times on the web.

### Keys through the controller of the cursors

`cursor_controller`. A row is as in `typing`, with the events, the closing characters that the editor follows and the cursors after undo. A pair is `(` and `)`, of which the second is typed over.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: type a letter | 16991.1 | 6591.5 | 9876.6 | 0.39 | 0.58 |
| 100 lines, 1 cursor: type a pair | 28503.3 | 12722.1 | 24069.7 | 0.45 | 0.84 |
| 100 lines, 1 cursor: Enter and a letter | 63168.9 | 17403.4 | 19386.8 | 0.28 | 0.31 |
| 100 lines, 1 cursor: delete a character | 8791.7 | 4233.1 | 8676.0 | 0.48 | 0.99 |
| 100000 lines, 1 cursor: type a letter | 17285.2 | 6670.1 | 9589.3 | 0.39 | 0.55 |
| 100000 lines, 1 cursor: type a pair | 31436.2 | 14429.4 | 27290.8 | 0.46 | 0.87 |
| 100000 lines, 1 cursor: Enter and a letter | 283103.0 | 17578.6 | 19502.0 | 0.06 | 0.07 |
| 100000 lines, 1 cursor: delete a character | 8449.7 | 4219.7 | 8697.1 | 0.50 | 1.03 |
| 100000 lines, 1000 cursors: type a letter | 13543.7 | 6656.7 | 8834.3 | 0.49 | 0.65 |
| 100000 lines, 1000 cursors: type a pair | 14262.4 | 7916.3 | 11272.5 | 0.56 | 0.79 |
| 100000 lines, 1000 cursors: Enter and a letter | 208992.9 | 14704.8 | 17428.0 | 0.07 | 0.08 |
| 100000 lines, 1000 cursors: delete a character | 8748.8 | 4904.6 | 6747.6 | 0.56 | 0.77 |

### Commands for whole lines

`lines_operations`. A row is one command with its step to undo, which is taken back, in nanoseconds. "Selected" are the 10000 lines of one selection. A part of the rows: up is as down, and outdent as indent where it is not there.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: copyLinesDownAction | 101527.3 | 10350.0 | 24986.7 | 0.10 | 0.25 |
| 100 lines, 1 cursor: moveLinesDownAction | 257876.3 | 14974.3 | 31528.7 | 0.06 | 0.12 |
| 100 lines, 1 cursor: indentLines | 268636.3 | 9640.0 | 22162.6 | 0.04 | 0.08 |
| 100000 lines, 1 cursor: copyLinesDownAction | 1465116.7 | 12475.1 | 28501.1 | 0.01 | 0.02 |
| 100000 lines, 1 cursor: duplicateSelection | 17159.9 | 8447.4 | 19428.9 | 0.49 | 1.13 |
| 100000 lines, 1 cursor: moveLinesDownAction | 2937875.0 | 18672.1 | 36671.7 | 0.01 | 0.01 |
| 100000 lines, 1 cursor: indentLines | 113715.4 | 9684.5 | 23237.0 | 0.09 | 0.20 |
| 100000 lines, 1 cursor: insertLineAfter | 1029517.9 | 12770.8 | 27554.3 | 0.01 | 0.03 |
| 100000 lines, 1000 cursors: copyLinesDownAction | 15106271.0 | 9115250.0 | 15694500.0 | 0.60 | 1.04 |
| 100000 lines, 1000 cursors: moveLinesDownAction | 14172694.7 | 8997250.0 | 15273500.0 | 0.63 | 1.08 |
| 100000 lines, 1000 cursors: indentLines | 13411986.0 | 8974500.0 | 15376500.0 | 0.67 | 1.15 |
| 100000 lines, 1000 cursors: insertLineAfter | 798144584.0 | 10652333.3 | 15459000.0 | 0.01 | 0.02 |
| 100000 lines, 10000 selected: copyLinesDownAction | 7501125.0 | 4656714.3 | 7842250.0 | 0.62 | 1.05 |
| 100000 lines, 10000 selected: moveLinesDownAction | 2107273.8 | 77249.4 | 594274.5 | 0.04 | 0.28 |
| 100000 lines, 10000 selected: indentLines | 17160000.0 | 9685000.0 | 14230000.0 | 0.56 | 0.83 |
| 100000 lines, 10000 selected: outdentLines | 14815763.7 | 14012333.3 | 24377000.0 | 0.95 | 1.65 |
| 100000 lines, 1 cursor: deleteLines | 1507377.2 | 12749.8 | 27263.3 | 0.01 | 0.02 |
| 100000 lines, 1 cursor: deleteAllLeft | 76592.9 | 14386.9 | 18980.5 | 0.19 | 0.25 |
| 100000 lines, 1 cursor: deleteAllRight | 92349.1 | 10789.9 | 19470.7 | 0.12 | 0.21 |
| 100000 lines, 1 cursor: joinLines | 1728395.8 | 17444.0 | 29807.6 | 0.01 | 0.02 |
| 100000 lines, 1 cursor: reverseLines | 122362875.0 | 107651000.0 | 171416000.0 | 0.88 | 1.40 |
| 100000 lines, 1 cursor: removeDuplicateLines | 115777459.0 | 89996000.0 | 154188000.0 | 0.78 | 1.33 |
| 100000 lines, 1 cursor: transpose | 2527.3 | 2009.3 | 3213.8 | 0.80 | 1.27 |
| 100000 lines, 1 cursor: trimTrailingWhitespace | 4562904.7 | 4160428.6 | 5232666.7 | 0.91 | 1.15 |
| 100000 lines, 1000 cursors: deleteLines | 14904139.0 | 8726750.0 | 12348666.7 | 0.59 | 0.83 |
| 100000 lines, 1000 cursors: deleteAllLeft | 30612208.0 | 9562750.0 | 13072000.0 | 0.31 | 0.43 |
| 100000 lines, 1000 cursors: deleteAllRight | 26319479.5 | 9647666.7 | 13330000.0 | 0.37 | 0.51 |
| 100000 lines, 1000 cursors: joinLines | 14170069.3 | 10148250.0 | 13776666.7 | 0.72 | 0.97 |
| 100000 lines, 1000 cursors: reverseLines | 14095021.0 | 9126750.0 | 13309000.0 | 0.65 | 0.94 |
| 100000 lines, 1000 cursors: removeDuplicateLines | 13582333.0 | 8988750.0 | 13430333.3 | 0.66 | 0.99 |
| 100000 lines, 1000 cursors: transpose | 3298704.2 | 1925187.5 | 2814181.8 | 0.58 | 0.85 |
| 100000 lines, 1000 cursors: trimTrailingWhitespace | 7975427.2 | 5989333.3 | 8072250.0 | 0.75 | 1.01 |
| 100000 lines, 10000 selected: deleteLines | 9249402.7 | 4594428.6 | 7381000.0 | 0.50 | 0.80 |
| 100000 lines, 10000 selected: deleteAllLeft | 9837694.3 | 4660714.3 | 7331000.0 | 0.47 | 0.75 |
| 100000 lines, 10000 selected: deleteAllRight | 8426708.3 | 4847142.9 | 7287600.0 | 0.58 | 0.86 |
| 100000 lines, 10000 selected: joinLines | 113493250.0 | 8084250.0 | 11126000.0 | 0.07 | 0.10 |
| 100000 lines, 10000 selected: reverseLines | 12198805.7 | 9807750.0 | 16095500.0 | 0.80 | 1.32 |
| 100000 lines, 10000 selected: removeDuplicateLines | 12833083.3 | 8495750.0 | 15362000.0 | 0.66 | 1.20 |
| 100000 lines, 10000 selected: transpose | 3668.5 | 2799.6 | 3923.3 | 0.76 | 1.07 |
| 100000 lines, 10000 selected: trimTrailingWhitespace | 4740083.3 | 4452714.3 | 5252666.7 | 0.94 | 1.11 |
| 100000 lines, 1 cursor: transformToUppercase | 18477.0 | 8013.7 | 16103.3 | 0.43 | 0.87 |
| 100000 lines, 1 cursor: transformToTitlecase | 75875.1 | 8063.6 | 16818.7 | 0.11 | 0.22 |
| 100000 lines, 1 cursor: transformToKebabcase | 91801.8 | 8063.4 | 16958.1 | 0.09 | 0.18 |
| 100000 lines, 1000 cursors: transformToUppercase | 10654916.7 | 7430000.0 | 12152333.3 | 0.70 | 1.14 |
| 100000 lines, 1000 cursors: transformToTitlecase | 10719291.7 | 7524250.0 | 12055333.3 | 0.70 | 1.12 |
| 100000 lines, 1000 cursors: transformToKebabcase | 10889208.3 | 7673000.0 | 12189000.0 | 0.70 | 1.12 |
| 100000 lines, 10000 selected: transformToUppercase | 11078139.0 | 9510000.0 | 15923500.0 | 0.86 | 1.44 |
| 100000 lines, 10000 selected: transformToLowercase | 11099194.3 | 9435750.0 | 15856000.0 | 0.85 | 1.43 |
| 100000 lines, 10000 selected: transformToTitlecase | 13770263.7 | 12676666.7 | 20857000.0 | 0.92 | 1.51 |
| 100000 lines, 10000 selected: transformToSnakecase | 11217444.3 | 11844000.0 | 18488500.0 | 1.06 | 1.65 |
| 100000 lines, 10000 selected: transformToCamelcase | 11921763.7 | 10118333.3 | 19017000.0 | 0.85 | 1.60 |
| 100000 lines, 10000 selected: transformToPascalcase | 15224270.5 | 13712333.3 | 20437500.0 | 0.90 | 1.34 |
| 100000 lines, 10000 selected: transformToKebabcase | 11351847.3 | 11953000.0 | 18785000.0 | 1.05 | 1.65 |
| 100000 lines, 10000 selected in Vietnamese: transformToUppercase | 11713819.3 | 13299666.7 | 17617500.0 | 1.14 | 1.50 |
| 100000 lines, 10000 selected in Vietnamese: transformToLowercase | 11475403.0 | 13156666.7 | 17509000.0 | 1.15 | 1.53 |
| 100000 lines, 10000 selected in Vietnamese: transformToTitlecase | 19555604.5 | 20442500.0 | 23806500.0 | 1.05 | 1.22 |
| 100000 lines, 10000 selected in Vietnamese: transformToSnakecase | 15286104.5 | 15453500.0 | 20239500.0 | 1.01 | 1.32 |
| 100000 lines, 10000 selected in Vietnamese: transformToCamelcase | 12326722.3 | 13252000.0 | 18099000.0 | 1.08 | 1.47 |
| 100000 lines, 10000 selected in Vietnamese: transformToPascalcase | 16731062.5 | 21879000.0 | 21992000.0 | 1.31 | 1.31 |
| 100000 lines, 10000 selected in Vietnamese: transformToKebabcase | 15507125.0 | 15734500.0 | 20068000.0 | 1.01 | 1.29 |
| 100 lines, 1 cursor: sortLinesAscending | 1590998.2 | 108329.7 | 195333.3 | 0.07 | 0.12 |
| 100000 lines, 1 cursor: sortLinesAscending | 239204375.0 | 148505000.0 | 234403000.0 | 0.62 | 0.98 |
| 100000 lines, 1000 cursors: sortLinesAscending | 811987.2 | 1230280.0 | 911225.8 | 1.52 | 1.12 |
| 100000 lines, 10000 selected: sortLinesAscending | 25938125.0 | 13067333.3 | 21115000.0 | 0.50 | 0.81 |
| 100000 lines, 10000 selected in Vietnamese: sortLinesAscending | 40424209.0 | 20021500.0 | 37672000.0 | 0.50 | 0.93 |
| 10000 lines, 5000 selected in Han: sortLinesAscending | 101143959.0 | 45225000.0 | 95001000.0 | 0.45 | 0.94 |

To indent 10000 selected lines was 1.6 times as slow as upstream on the web and is ahead since 2026-12-31, see "Many places changed by one command". The other rows here are from before that. Those with 1000 edits or 10000 lines that are behind on the web by up to 16% took 0.5 to 2.4 ms more, and were not measured again.

The rows of `reverseLines`, of `removeDuplicateLines`, of the case (`transformTo`) and of `sortLinesAscending` are the median of 5 runs without other work. The others are from two single runs while the machine had other work, the second from `deleteLines` on: the rows of the same commands differ by up to 1.3 times between them for the port, one by nearly 2, and one by 3 for upstream. So only what is far apart says something. In a small file only two of them are behind: to transpose and to trim takes 1.38 and 1.32 times as long on the web, 1 and 2 µs more.

To reverse all of 100000 lines or to delete their duplicates is 15 and 26 ms faster ahead of time, with undo, and 49 and 38 ms slower on the web. Working out the edit is 10 ms of it. The rest is the model with a text of 3 MB that is replaced and comes back, and the view model that is told of 100000 changed lines. A profile has no large part: the most are 8% for the garbage and 7% for making strings. To replace all matches takes the same way.

With 1000 cursors that each have one line there is nothing to sort. The row is 0.4 ms behind ahead of time and 0.1 on the web: 0.5 ms are for setting the cursors, the rest for looking at 1000 selections in order. It was measured in a run without the other rows. After them upstream takes 0.97 ms. The lines of Han begin with the same 200 characters, which the port has to compare and not to look up.

To sort needs memory for the keys of the lines, which goes away afterwards. The most that a process had, with all rows of sorting: 404 to 415 MB in the port ahead of time, 596 to 750 MB on the web, 834 to 907 MB in upstream; with a command that changes two letters 84, 243 and 352 MB. The tables of the order are 0.4 MB while a command runs, and none after it.

The case of 10000 selected lines is up to 1.06 times as slow ahead of time in ASCII, and with Vietnamese up to 1.15 times, but 1.31 times for Pascal case: 5 ms more. That is the work on the letters, 0.2 million characters here, for which Node has compiled code of its own. Dart has none that is right for all letters, see `letter_case.dart`: Pascal case with Vietnamese takes 86 ns for a character against 40, upper case 8 against 3. On the web all of them are 4 to 8 ms behind; what takes the time there was not looked for.

### Many places changed by one command

A command that changes 100,000 places, with its step to undo, which is taken back. On 2026-12-31 each step below was built and all were run in turn with upstream, on an M1, the median of 3 runs, in ms.

| | Tabs | Paste | Comments | 10000 lines |
|---|---:|---:|---:|---:|
| Upstream | 146.8 | 147.8 | 174.2 | 17.2 |
| AOT, before | 155.2 | 183.7 | 157.3 | 16.0 |
| AOT, injected text asked for once | 119.5 | 147.5 | 120.9 | 12.5 |
| AOT, no sorting of what is in order | 98.5 | 118.4 | 115.6 | 10.2 |
| AOT, one byte for a character in the undo step | 101.0 | 124.1 | 118.0 | 10.8 |
| AOT, columns of ASCII | 101.3 | 122.0 | 118.3 | 9.7 |
| Web, before | 198.4 | 203.7 | 215.2 | 25.9 |
| Web, injected text asked for once | 138.2 | 150.9 | 162.9 | 21.7 |
| Web, no sorting of what is in order | 126.0 | 132.9 | 161.2 | 20.1 |
| Web, one byte for a character in the undo step | 123.1 | 126.2 | 154.6 | 18.9 |
| Web, columns of ASCII | 124.7 | 125.9 | 154.0 | 14.2 |

"Tabs" is Convert Indentation to Tabs, "Paste" is a paste with `autoIndentOnPaste`, "Comments" is Add Line Comment to all lines, and "10000 lines" indents a selection of so many.

- **Most of the time went into the view model and not into the text.** It asked for the injected text of each changed line, although a text seldom has any. Now it asks once for lines that follow each other, and not at all if the text has none.
- **The undo step in fewer bytes is for the memory.** Ahead of time it costs 2 to 6 ms, on the web it gains 1 to 7. One conversion to tabs keeps 4.4 MB and not 7.5 ahead of time, and 0.9 and not 3.9 on the web.
- **The most memory that a process had** did not grow for the same number of commands: for one of them 93 and 94 MB with 10000 lines, and 111 and 105 MB with the tabs, ahead of time. In the program of the benchmark, which runs for a fixed time, a faster command runs more often. There it was 105 and 148 MB ahead of time for 10000 lines, and 251 and 300 for the tabs. On the web it was 295 and 286, and 565 and 526, in upstream 411 and 613.
- **A letter, an undo of a small edit and the opening of a file** take as long as before: of 25 rows on both, none is more than 2% slower. With 50 cursors a letter and its undo take 0.21 ms and not 0.27 ahead of time, and 0.32 and not 0.38 on the web. A first version was 3 to 5% slower with a typed letter, because it also looked at the order of a single edit.

### Comments

`comments`, median of 5 runs on an M1. A row is one command with its step to undo, which is taken back, in nanoseconds. "Again" is the same command where the comments are there already. `removeCommentLine` finds none to remove.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: blockComment | 40122.3 | 8491.4 | 15907.9 | 0.21 | 0.40 |
| 100 lines, 1 cursor: commentLine | 52392.2 | 8316.4 | 15755.7 | 0.16 | 0.30 |
| 100 lines, 1 cursor: addCommentLine | 57102.3 | 8315.3 | 15689.5 | 0.15 | 0.27 |
| 100 lines, 1 cursor: removeCommentLine | 3079.7 | 863.4 | 1216.8 | 0.28 | 0.40 |
| 100 lines, 1 cursor: commentLine again | 61780.6 | 8427.3 | 15862.4 | 0.14 | 0.26 |
| 100000 lines, 1 cursor: blockComment | 43304.3 | 8727.7 | 17149.2 | 0.20 | 0.40 |
| 100000 lines, 1 cursor: commentLine | 56669.4 | 8676.2 | 16968.8 | 0.15 | 0.30 |
| 100000 lines, 1 cursor: addCommentLine | 60560.1 | 8668.9 | 16930.8 | 0.14 | 0.28 |
| 100000 lines, 1 cursor: removeCommentLine | 3102.7 | 861.6 | 1260.9 | 0.28 | 0.41 |
| 100000 lines, 1 cursor: commentLine again | 64681.5 | 8748.3 | 17119.0 | 0.14 | 0.26 |
| 100000 lines, 1000 cursors: blockComment | 11958166.7 | 7815250.0 | 10255000.0 | 0.65 | 0.86 |
| 100000 lines, 1000 cursors: commentLine | 12803000.0 | 7917000.0 | 11904000.0 | 0.62 | 0.93 |
| 100000 lines, 1000 cursors: addCommentLine | 12865403.0 | 7990500.0 | 11857666.7 | 0.62 | 0.92 |
| 100000 lines, 1000 cursors: removeCommentLine | 3562356.6 | 772820.5 | 981838.7 | 0.22 | 0.28 |
| 100000 lines, 1000 cursors: commentLine again | 12632500.0 | 7981500.0 | 11696333.3 | 0.63 | 0.93 |
| 100000 lines, all selected: blockComment | 113580.7 | 11428.3 | 23939.9 | 0.10 | 0.21 |
| 100000 lines, all selected: commentLine | 171120083.0 | 158269000.0 | 214624000.0 | 0.92 | 1.25 |
| 100000 lines, all selected: addCommentLine | 174200000.0 | 118300000.0 | 154000000.0 | 0.68 | 0.88 |
| 100000 lines, all selected: removeCommentLine | 5091069.5 | 3993000.0 | 7665250.0 | 0.78 | 1.51 |
| 100000 lines, all selected: commentLine again | 165686166.0 | 161448000.0 | 208010000.0 | 0.97 | 1.26 |

- **All of 100,000 lines** took 1.24 times as long as upstream on the web until 2026-12-31. The command itself was a small part of it, about 26 of 228 ms on an M1 Pro. The rest was the change of 100,000 places, see "Many places changed by one command". Only `addCommentLine` was measured again. `removeCommentLine` changes nothing and only reads the lines, 7.7 ms against 5.1.
- **In CSS,** where these commands make block comments, nothing grows faster than the text, on an M1 Pro with the port alone: 50,000 and 100,000 selected lines without comments take 3 and 6 ms to add and as long to remove, with a comment in each line 21 and 45 ms to add, which finds nothing to do, and 110 and 244 ms to remove. Toggling takes 0.01 ms, as it looks at the first and the last line only. 500 and 1000 cursors take 5 and 9 ms.
- **A text that a grammar of `dextmate` colors,** 100,000 lines on the VM of an M1 Pro, one run: 14 µs for one cursor against 7 without the grammar, 10.1 ms against 9.1 for 1000 cursors, 220 ms against 197 for all lines.

### Carets

`caret_commands`, in 100,000 lines: the commands of `contrib/caretOperations`, `lineSelection`, `wordPartOperations` and `insertFinalNewLine`. A row sets the cursors, runs one command and takes its step to undo back, in nanoseconds for all cursors together. The medians of five runs on 2026-12-31 on an M1 Pro that was in use, load 7 to 10.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 1 cursor: moveCarretLeftAction | 20539.6 | 11363.1 | 21767.2 | 0.55 | 1.06 |
| 1 cursor: transposeLetters | 69376.1 | 8834.4 | 18525.1 | 0.13 | 0.27 |
| 1 cursor: expandLineSelection | 1389.0 | 1458.2 | 2635.6 | 1.05 | 1.90 |
| 1 cursor: cursorWordPartLeft | 2065.0 | 1877.7 | 3585.0 | 0.91 | 1.74 |
| 1 cursor: cursorWordPartRight | 2327.4 | 2128.6 | 3999.5 | 0.91 | 1.72 |
| 1 cursor: deleteWordPartLeft | 50441.2 | 8501.4 | 17945.5 | 0.17 | 0.36 |
| 1 cursor: insertFinalNewLine | 621879.6 | 8671.4 | 19471.8 | 0.01 | 0.03 |
| 1000 cursors: moveCarretLeftAction | 11599750.0 | 8672250.0 | 13143666.7 | 0.75 | 1.13 |
| 1000 cursors: transposeLetters | 13474555.3 | 7866000.0 | 11263666.7 | 0.58 | 0.84 |
| 1000 cursors: expandLineSelection | 1415674.2 | 995548.4 | 1318782.6 | 0.70 | 0.93 |
| 1000 cursors: cursorWordPartLeft | 2220979.2 | 1312087.0 | 1994400.0 | 0.59 | 0.90 |
| 1000 cursors: cursorWordPartRight | 2375833.3 | 1439523.8 | 2372384.6 | 0.61 | 1.00 |
| 1000 cursors: deleteWordPartLeft | 10671889.0 | 7283400.0 | 10533666.7 | 0.68 | 0.99 |

With one cursor the commands that only move it or select take 0.6 to 1.7 µs longer than upstream on the web, and to select a line 0.07 µs longer on the VM. With 1000 cursors, where the work for each cursor counts, they are faster or level. A profile of the web build shows where: to select a line takes 2.19 µs there and 1.22 upstream, and three quarters of the difference are the events of a cursor that has moved. To send them takes 0.48 µs and 0.10, to compare the cursors with those before 0.34 and 0.12, and to show the cursor 0.23 and 0.06. Every key that moves a cursor pays that, not only these commands. To move by a part of a word has another 0.24 µs in the search for the end of a word, which asks for the class of each character. To move selected text takes 1.06 and 1.13 times as long on the web; the port also takes whole characters and touching selections into account.

### Several cursors

`multicursor`, in a text of 100,000 lines: the commands of `contrib/multicursor` and the marks on the other places with the selected text, in nanoseconds. A row with a command sets the cursors first. The medians of three runs on 2027-01-01 on an M1 Pro:

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| set 10000 cursors | 6753025.0 | 4871571.4 | 7150250.0 | 0.72 | 1.06 |
| 1 cursors: one below | 5186.5 | 3803.2 | 7603.2 | 0.73 | 1.47 |
| 1000 cursors: one below | 11853736.3 | 2625833.3 | 4641000.0 | 0.22 | 0.39 |
| 5000 cursors: one below | 240709458.0 | 16249000.0 | 25907000.0 | 0.07 | 0.11 |
| a cursor below, 200 times | 69824583.0 | 41201000.0 | 74947000.0 | 0.59 | 1.07 |
| 10000 lines: cursors at the ends | 21890375.0 | 14722333.3 | 24622000.0 | 0.67 | 1.12 |
| the next match | 559758.0 | 60049.6 | 45434.9 | 0.11 | 0.08 |
| the word, then 200 matches | 83924583.0 | 19872500.0 | 32861000.0 | 0.24 | 0.39 |
| the match before | 566199.5 | 61245.2 | 46460.9 | 0.11 | 0.08 |
| skip a match | 561226.1 | 58121.4 | 42491.4 | 0.10 | 0.08 |
| all 10000 matches | 27114729.0 | 21453500.0 | 34945000.0 | 0.79 | 1.29 |
| the word at 1000 cursors | 7897239.7 | 2129200.0 | 3645000.0 | 0.27 | 0.46 |
| select a frequent word | 498920.4 | 671177.8 | 507611.1 | 1.35 | 1.02 |
| select a word that is there once | 195291.9 | 1316652.2 | 199906.0 | 6.74 | 1.02 |
| move without a selection | 1332.9 | 897.3 | 1837.2 | 0.67 | 1.38 |

- **A cursor added to many** no longer takes longer with the square of their number: upstream sorts the cursors and lets each one look for its like again, 241 ms for one more line under 5000 cursors.
- **The next match** is looked for from the cursor on. In the profile of upstream three quarters of the time go into all 10,000 marks, which it takes away and sets again. Here one of them goes.
- **A word that is there once** takes 1.3 ms ahead of time to select, against 0.2: the whole text is searched, and V8 looks for a text with `indexOf` many characters at a time, which Dart on the VM does not. It is a sixth of a frame with 120 Hz, in a text of this size, and is done once for each selection. Upstream does the same at the same moment.
- **A selected text of more than about 32,700 letters** has no next match at all: a `RegExp` of that length throws, on the VM as in V8. VS Code needs none for a text within one line whose case counts, and finds it. Not repaired, because it takes a search of our own beside the `RegExp`.
- **All 10000 matches on the web** take 8 ms longer. In the profile nine tenths of it set the 10,000 cursors, and more than half of that are their ranges, which follow the text; the search is below a tenth.
- **A frequent word** has its marks around the lines in view since 2027-01-02, and not at the top of the text. The row is from that day; before, it took 530 µs ahead of time and 421 on the web. See "The symbol at the cursor".
- **One cursor below** and **a move without a selection** take 2.4 and 0.5 µs longer on the web.
- **At rest** there is no timer and no list of matches without a selection. Upstream starts a timer after each move by the user.

### The symbol at the cursor

`word_highlighter`, in the same text of 100,000 lines: the marks of the word at the cursor, as they come once after the pause, and a move of the cursor with these marks alone in the editor. On upstream's side the promises between the steps are left out. In nanoseconds, the medians of three runs on 2027-01-02 on an M1 Pro:

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| a word that is there once | 705463.3 | 1347043.5 | 743473.7 | 1.91 | 1.05 |
| a word of one letter that is there once | 1437513.9 | 2053666.7 | 2151071.4 | 1.43 | 1.50 |
| a move with the mark of one word | 1286.0 | 573.0 | 1172.7 | 0.45 | 0.91 |
| a scroll by 3 lines with the mark of one word | 598.7 | 657.8 | 1340.2 | 1.10 | 2.24 |
| a frequent word | 1566143.7 | 846805.6 | 721463.4 | 0.54 | 0.46 |
| a move with the marks of a frequent word | 1144.2 | 628.2 | 1257.6 | 0.55 | 1.10 |
| a scroll by 3 lines with a frequent word | 607.2 | 1412.3 | 2258.5 | 2.33 | 3.72 |
| a scroll to another place with a frequent word | 820.5 | 746707.3 | 632937.5 | 910.06 | 771.40 |

- **A scroll with a frequent word** brings marks to the lines that come into view, which upstream does not do (#433). Before, such a scroll took 0.67 µs ahead of time and 1.3 on the web, as one with the mark of one word still does: nobody listens then. With more than 999 places each scroll looks whether the lines in view have their marks. About 500 places away from the last search it looks again, and that is in the 0.7 µs more. Only who pulls the scrollbar over the whole text makes a search with each picture, 0.75 ms.
- **A frequent word** took 0.58 ms before, for the first 999 of the text. Upward and downward it is a little more than is needed.
- **In texts of another form,** ahead of time, one run: a line of 1.1 MB that is wrapped, 0.36 ms for a word, 14 µs for a scroll by 3 lines and 0.30 ms for a jump. 90,000 lines that are folded, 0.34 ms, 5 µs and 0.69 ms. A line of 5 MB beside a fold, 0.59 ms for each line that comes into view.
- **Two selected lines that are there 50,000 times** take 30 ms, once for each selection, and 0.54 ms for a jump after it. Where such a text begins depends on the one before, as with `a\na`, so all of them have to be found. Before, it was 0.77 ms for the first 999. This is only with `editor.selectionHighlightMultiline`, which is off by default, and not if the text cannot overlap itself.
- **A move** costs no timer of its own while one runs. Upstream stops one and starts another with each move.
- **A word that is there once** is looked for in the whole text, and V8 finds it faster than Dart on the VM, as with the marks of a selection above. It is 1.3 ms, once after a pause and never while the cursor moves. In a text of more than 300,000 lines or 20 MB nothing is looked for, so that the longest search in one text is a few milliseconds. With `multiFile`, which is not the default, there is one for each open text, as upstream.
### Snippets

`snippet`: a loop of three lines with five places, of which the first is at three, at one cursor and at many, in files of 100 and 100,000 lines. Nanoseconds for all cursors together, one run on 2027-01-01 on an M1 Pro that was in use, load 2 to 5.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: insert at 1 cursors, and undo | 124046.6 | 30244.9 | 74752.6 | 0.24 | 0.60 |
| 100 lines: go through it at 1 cursors | 170560.1 | 42455.5 | 91967.8 | 0.25 | 0.54 |
| 100 lines: a letter in the placeholder at 1 cursors, and undo | 288171.6 | 18744.0 | 39396.8 | 0.07 | 0.14 |
| 100 lines: insert at 100 cursors, and undo | 8991104.3 | 2148500.0 | 3162444.4 | 0.24 | 0.35 |
| 100 lines: go through it at 100 cursors | 13971305.7 | 2857636.4 | 4484428.6 | 0.20 | 0.32 |
| 100 lines: a letter in the placeholder at 100 cursors, and undo | 55142958.0 | 1944937.5 | 2640750.0 | 0.04 | 0.05 |
| 100 lines: a letter in 1000 mirrors in a line, and undo | 155952958.0 | 3389555.6 | 4515000.0 | 0.02 | 0.03 |
| 100 lines: 1000 transforms | 445931709.0 | 8788750.0 | 12900333.3 | 0.02 | 0.03 |
| 100000 lines: insert at 1 cursors, and undo | 1120915.1 | 33823.9 | 77929.2 | 0.03 | 0.07 |
| 100000 lines: go through it at 1 cursors | 1129577.1 | 44121.1 | 101915.0 | 0.04 | 0.09 |
| 100000 lines: a letter in the placeholder at 1 cursors, and undo | 91214.1 | 18774.4 | 40099.2 | 0.21 | 0.44 |
| 100000 lines: insert at 1000 cursors, and undo | 643815833.0 | 59049000.0 | 75434000.0 | 0.09 | 0.12 |
| 100000 lines: go through it at 1000 cursors | 715142833.0 | 68956000.0 | 90641000.0 | 0.10 | 0.13 |
| 100000 lines: a letter in the placeholder at 1000 cursors, and undo | 202562958.0 | 52670000.0 | 60556000.0 | 0.26 | 0.30 |
| 100000 lines: a letter in 1000 mirrors in a line, and undo | 93338917.0 | 3465222.2 | 4405428.6 | 0.04 | 0.05 |
| 100000 lines: 1000 transforms | 446384791.0 | 9125000.0 | 12948000.0 | 0.02 | 0.03 |

To insert at 1000 cursors takes 0.06 s, upstream 0.64. The template is read once, the edits are made in one step, and the decorations of all cursors in one change. 1000 transforms are one edit here, upstream looks for the text before each of them again.

A letter in 1000 mirrors in one line took 0.4 s, as upstream with a line that grows, and 1000 cursors in one line without a snippet took 0.36. The line has thousands of pieces then, and each place in it was looked for from its start. Now that goes through the tree after 16 pieces, and a letter together with its undo takes 3.5 ms.

### Suggestions

`suggest`: lists of 1000 to 100,000 items such as `getModelLine`, a ninth of them snippets. `each letter` is the filter and the order after one more letter, as an average over the word. Nanoseconds, one run on 2027-01-02 on an M1 Pro that was in use.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 1000 items: ask a provider and sort | 555542.0 | 276000.0 | 749000.0 | 0.50 | 1.35 |
| 1000 items: make them | 68386.0 | 79422.2 | 92382.2 | 1.16 | 1.35 |
| 1000 items: show all | 43567.0 | 15911.6 | 18891.6 | 0.37 | 0.43 |
| 1000 items: type s, each letter | 154504.1 | 44903.0 | 45969.6 | 0.29 | 0.30 |
| 1000 items: type set, each letter | 252162.5 | 94271.9 | 96720.4 | 0.37 | 0.38 |
| 1000 items: type getmodel, each letter | 70956.6 | 26991.0 | 28780.7 | 0.38 | 0.41 |
| 1000 items: type onDidChange, each letter | 42085.0 | 15709.1 | 17057.1 | 0.37 | 0.41 |
| 1000 items: type zzz, each letter | 31781.6 | 3449.4 | 3760.6 | 0.11 | 0.12 |
| 1000 items: the letters set at once | 607344.2 | 232093.8 | 243459.0 | 0.38 | 0.40 |
| 10000 items: ask a provider and sort | 4890958.0 | 3676000.0 | 4384000.0 | 0.75 | 0.90 |
| 10000 items: make them | 709345.2 | 832388.9 | 938906.3 | 1.17 | 1.32 |
| 10000 items: show all | 432112.3 | 149710.0 | 169104.7 | 0.35 | 0.39 |
| 10000 items: type s, each letter | 1598845.8 | 439470.6 | 439426.5 | 0.27 | 0.27 |
| 10000 items: type set, each letter | 1983885.4 | 679568.2 | 667500.0 | 0.34 | 0.34 |
| 10000 items: type getmodel, each letter | 753804.6 | 293231.5 | 300583.3 | 0.39 | 0.40 |
| 10000 items: type onDidChange, each letter | 438482.6 | 156734.4 | 161192.7 | 0.36 | 0.37 |
| 10000 items: type zzz, each letter | 327516.3 | 30816.9 | 30396.2 | 0.09 | 0.09 |
| 10000 items: the letters set at once | 3042654.2 | 1155038.5 | 1193000.0 | 0.38 | 0.39 |
| 100000 items: ask a provider and sort | 106846291.0 | 68683000.0 | 67749000.0 | 0.64 | 0.63 |
| 100000 items: make them | 16571083.5 | 17106000.0 | 13156666.7 | 1.03 | 0.79 |
| 100000 items: show all | 10126319.7 | 2762000.0 | 1671866.7 | 0.27 | 0.17 |
| 100000 items: type s, each letter | 19775791.5 | 4623125.0 | 4546625.0 | 0.23 | 0.23 |
| 100000 items: type set, each letter | 27666489.5 | 7587500.0 | 9911000.0 | 0.27 | 0.36 |
| 100000 items: type getmodel, each letter | 8047597.2 | 2462944.4 | 3019333.3 | 0.31 | 0.38 |
| 100000 items: type onDidChange, each letter | 4792142.3 | 1419333.3 | 1596250.0 | 0.30 | 0.33 |
| 100000 items: type zzz, each letter | 4638567.6 | 446764.7 | 319906.3 | 0.10 | 0.07 |
| 100000 items: the letters set at once | 31570500.0 | 11658000.0 | 12478333.3 | 0.37 | 0.40 |

A letter with 100,000 items takes at most 10 ms, upstream 28. To make the items takes up to a third longer, because what the filter needs is worked out there; with the sorting, which each list needs, it is faster again, but for a list of 1000 on the web, 0.75 ms instead of 0.56. The time to ask has the pauses between the slices in it.

All of it comes in slices of 4 ms in an editor: the items of a provider, their order, the distance to the cursor, the filter and the ranking. With 100,000 items the longest turn of the event loop is 4 to 5 ms on the web, from the key to the list, and 6 to 7 ms on the VM, where the collector of garbage adds to a slice; before, one was 47 ms. Upstream does a letter in one turn.

### Words of the open texts

`word_suggestions`: the words of a text with lines such as `  final name7919 = call(value31, 'text', 1);`. With many words the list ends at 10,000, with few all lines are read. Upstream is the worker without the time to send the text to it in full, which it needs once. Nanoseconds, three runs on 2027-01-02 on an M1 Pro that was in use.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 1000 lines, many words: the first list | 1288000.0 | 590000.0 | 1443000.0 | 0.458 | 1.120 |
| 1000 lines, many words: a list after a letter | 1265957.0 | 165000.0 | 386000.0 | 0.130 | 0.305 |
| 100000 lines, many words: the first list | 8335709.0 | 3241000.0 | 6438000.0 | 0.389 | 0.772 |
| 100000 lines, many words: a list after a letter | 5226249.0 | 160000.0 | 331000.0 | 0.031 | 0.063 |
| 1000 lines, few words: the first list | 926375.0 | 415000.0 | 717000.0 | 0.448 | 0.774 |
| 1000 lines, few words: a list after a letter | 881208.0 | 107000.0 | 212000.0 | 0.121 | 0.241 |
| 100000 lines, few words: the first list | 92622999.0 | 42012000.0 | 87784000.0 | 0.454 | 0.948 |
| 100000 lines, few words: a list after a letter | 88558291.0 | 119000.0 | 209000.0 | 0.001 | 0.002 |

The port works between other events, in slices of 4 ms; the longest turn was 4.2 to 4.7 ms with 100,000 lines. The words of a text with 100,000 lines take 1.5 MB with many words and 0.5 MB with few, and nothing before somebody asks. Upstream keeps a second copy of the text in the worker instead.

One row is behind: the first list of 1000 lines with many words on the web, 1.4 ms instead of 1.3. It is needed once for each text, and the program has other turns in between.

The rows have the definition of a word of a language without one. Those of the same form, such as that of TypeScript, are as fast. Another form goes through the expression: on the day of the measurement, before the loop was there, the first list of 100,000 lines took 26 ms ahead of time instead of 9, and 490 instead of 130 with few words. It holds up nothing, and a list after a letter took 1.3 ms.

### Frames around brackets

`bracket_frames`, in 100,000 lines with brackets that are 50 deep: one cursor that moves in a whole editor, 38 pairs inside, in nanoseconds for one move. In the rows "frames" the frames of upstream are asked for after each move, as if its pause were over. The medians of five runs on 2026-12-31 on an M1 Pro that was in use.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| no frames, in the same pair | 843.7 | 551.6 | 958.5 | 0.65 | 1.14 |
| no frames, to another pair | 844.4 | 553.7 | 962.2 | 0.66 | 1.14 |
| a held key, in the same pair | 1132.4 | 4132.5 | 1350.7 | 3.65 | 1.19 |
| a held key, to another pair | 1127.3 | 4460.4 | 1360.2 | 3.96 | 1.21 |
| frames, in the same pair | 18460.6 | 2831.1 | 8510.5 | 0.15 | 0.46 |
| frames, to another pair | 18633.1 | 3495.1 | 9852.5 | 0.19 | 0.53 |

With the two searches one after the other, each with an object for every pair around the cursor, a move with frames took 10.1 µs ahead of time and 25.1 on the web.

### Expanding the selection

`smart_select`: a text that is one pair of brackets as a whole, with the cursor in its middle. A row sets the cursor and expands the selection once or ten times, in nanoseconds. The medians of five runs on 2026-12-31 on an M1 Pro that was in use, load 7 to 10.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 1000 lines: the first time | 2086894.2 | 8851.3 | 10964.5 | 0.00 | 0.01 |
| 1000 lines: 10 times | 2013727.8 | 17168.9 | 25141.4 | 0.01 | 0.01 |
| 100000 lines: the first time | 128023916.0 | 9097.2 | 11730.4 | 0.00 | 0.00 |
| 100000 lines: 10 times | 127990500.0 | 17563.3 | 25445.1 | 0.00 | 0.00 |

Upstream goes from bracket to bracket through the text and stops after about 60 ms in one direction. The port asks the tree of all pairs, which the text keeps for its colors too. The tree was there already in each row; a text of which nobody has asked for brackets yet builds it with the first step. After the first step both keep the ranges.

Since then the events of a moved cursor cost less: no copy of the list of listeners for each batch, no list for the one cursor to show, and plain loops where a general comparison of lists or an iterator was used. Before and after in turn, medians of three runs on the same machine, load 5, in µs:

| 1 cursor | Web before | Web after | AOT before | AOT after |
|---|---:|---:|---:|---:|
| expandLineSelection | 2.44 | 1.96 | 1.45 | 1.27 |
| cursorWordPartLeft | 3.41 | 2.88 | 1.87 | 1.73 |
| cursorWordPartRight | 3.83 | 3.24 | 2.11 | 1.97 |
| moveCarretLeftAction | 21.9 | 19.7 | 11.0 | 11.0 |
| deleteWordPartLeft | 18.0 | 16.5 | 8.5 | 8.3 |

With 1000 cursors, and to type or delete, nothing changed: there the work for each cursor or the text is what counts. What is left of the difference on the web is spread over many small functions.

### Indentation

`indentation_commands`. A row is one command with its step to undo, which is taken back, in nanoseconds. "Right" is a text in which every line has the indentation that it should have, and "wrong" one in which none but the first has it.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, right: reindentlines | 817428.0 | 458371.0 | 119522.8 | 0.56 | 0.15 |
| 100 lines, right: reindentselectedlines | 12790.3 | 4958.6 | 2757.0 | 0.39 | 0.22 |
| 100 lines, right: indentationToTabs | 496414.3 | 283217.0 | 394848.5 | 0.57 | 0.80 |
| 100 lines, right: indentationToSpaces | 689592.3 | 24215.7 | 30438.0 | 0.04 | 0.04 |
| 100 lines, wrong: reindentlines | 992336.0 | 681644.4 | 512642.9 | 0.69 | 0.52 |
| 100 lines, wrong: reindentselectedlines | 72538.9 | 11872.4 | 19469.1 | 0.16 | 0.27 |
| 100000 lines, right: reindentlines | 899733583.0 | 478980000.0 | 123291000.0 | 0.53 | 0.14 |
| 100000 lines, right: reindentselectedlines | 13041.2 | 5179.9 | 3094.7 | 0.40 | 0.24 |
| 100000 lines, right: reindentselectedlines, 1000 cursors | 13172708.3 | 5102666.7 | 2517916.7 | 0.39 | 0.19 |
| 100000 lines, right: indentationToTabs | 146800000.0 | 101300000.0 | 124700000.0 | 0.69 | 0.85 |
| 100000 lines, right: indentationToSpaces | 152799708.0 | 6968600.0 | 12798000.0 | 0.05 | 0.08 |
| 100000 lines, wrong: reindentlines | 903860167.0 | 609896000.0 | 380423000.0 | 0.67 | 0.42 |
| 100000 lines, wrong: reindentselectedlines | 28990.4 | 11616.0 | 20440.9 | 0.40 | 0.71 |
| 100000 lines, wrong: reindentselectedlines, 1000 cursors | 34412333.0 | 17627000.0 | 23674500.0 | 0.51 | 0.69 |
| 100 lines, wrong: indent what is pasted | 445745.8 | 312416.7 | 406590.2 | 0.70 | 0.91 |
| 100000 lines, wrong: indent what is pasted | 147800000.0 | 122000000.0 | 125900000.0 | 0.83 | 0.85 |

- **Convert Indentation to Tabs and a paste that indents what is pasted** were behind in a large text until 2026-12-31, see "Many places changed by one command". The rows of these two are from that day, the others from before.
- **The indentation of a text that is right** needs an answer of four regular expressions for each line, which is what most of the time goes into. They are slower on the VM than in V8, see "Which of many expressions matches first". So each line is looked at once, and a rule is only asked when its answer counts. The first version, which asked as upstream does, was at 1.35 for the selected lines of a text that is right, and now is at 0.40.

### Regions that can be folded

`folding`, on the second Mac, an Apple M1, 3 runs in turn on 2027-01-01, load 2 to 5, in nanoseconds. The rows without "at most" are the provider by indentation alone: "anew" reads the whole text, the others follow one edit. "At most 5000" and "65000" are the option `foldingMaximumRegions`, and "update" finds the regions after an edit and brings the model and its decorations up to date. "With markers" is a language that has `#region`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 1000 lines: anew | 39845.1 | 63113.7 | 52118.0 | 1.58 | 1.31 |
| 1000 lines: after a letter | 41873.5 | 801.5 | 781.2 | 0.02 | 0.02 |
| 1000 lines: after a line | 43903.1 | 18860.6 | 15258.1 | 0.43 | 0.35 |
| 1000 lines, at most 5000: update after a letter | 148598.6 | 29394.7 | 23336.1 | 0.20 | 0.16 |
| 1000 lines, at most 5000: update after a line | 149269.0 | 47430.8 | 37642.3 | 0.32 | 0.25 |
| 1000 lines, at most 5000: fold all and unfold | 39921.7 | 24489.4 | 19893.4 | 0.61 | 0.50 |
| 1000 lines, at most 5000: fold one and unfold | 1698.6 | 1419.0 | 1848.3 | 0.84 | 1.09 |
| 1000 lines, at most 5000, all folded: update after a letter | 224285.3 | 49983.3 | 40984.6 | 0.22 | 0.18 |
| 1000 lines, at most 5000, all folded: update after a line | 219589.8 | 67109.4 | 53528.4 | 0.31 | 0.24 |
| 100000 lines: anew | 5958291.8 | 6589000.0 | 5564500.0 | 1.11 | 0.93 |
| 100000 lines: after a letter | 5973055.5 | 786.2 | 852.4 | 0.00 | 0.00 |
| 100000 lines: after a line | 5831000.0 | 1885687.5 | 1417136.4 | 0.32 | 0.24 |
| 100000 lines, at most 5000: update after a letter | 7944406.2 | 470687.5 | 329195.7 | 0.06 | 0.04 |
| 100000 lines, at most 5000: update after a line | 7962958.3 | 2350642.9 | 1749388.9 | 0.30 | 0.22 |
| 100000 lines, at most 5000: fold all and unfold | 710807.5 | 448455.9 | 318840.4 | 0.63 | 0.45 |
| 100000 lines, at most 5000: fold one and unfold | 99.3 | 290.9 | 858.9 | 2.93 | 8.65 |
| 100000 lines, at most 5000, all folded: update after a letter | 10349458.5 | 877527.8 | 657136.4 | 0.08 | 0.06 |
| 100000 lines, at most 5000, all folded: update after a line | 10344750.0 | 2757750.0 | 2006562.5 | 0.27 | 0.19 |
| 100000 lines, at most 65000: update after a letter | 21972187.5 | 2795666.7 | 2357714.3 | 0.13 | 0.11 |
| 100000 lines, at most 65000: update after a line | 21702729.0 | 5109000.0 | 4050500.0 | 0.24 | 0.19 |
| 100000 lines, at most 65000: fold all and unfold | 5588500.0 | 3006400.0 | 2486333.3 | 0.54 | 0.44 |
| 100000 lines, at most 65000: fold one and unfold | 143599.0 | 112708.3 | 122442.1 | 0.78 | 0.85 |
| 100000 lines, at most 65000, all folded: update after a letter | 38207187.5 | 5817500.0 | 3956125.0 | 0.15 | 0.10 |
| 100000 lines, at most 65000, all folded: update after a line | 37848500.0 | 7894500.0 | 5321666.7 | 0.21 | 0.14 |
| 1000 lines with markers: anew | 80595.5 | 333236.0 | 96621.0 | 4.13 | 1.20 |
| 1000 lines with markers: after a letter | 80831.4 | 1248.1 | 1034.4 | 0.02 | 0.01 |
| 1000 lines with markers: after a line | 82991.2 | 19193.5 | 15309.5 | 0.23 | 0.18 |
| 100000 lines with markers: anew | 9089448.0 | 32962000.0 | 9573250.0 | 3.63 | 1.05 |
| 100000 lines with markers: after a letter | 9136573.0 | 1236.7 | 1033.7 | 0.00 | 0.00 |
| 100000 lines with markers: after a line | 9185906.2 | 1884625.0 | 1427863.6 | 0.21 | 0.16 |

- **After a letter in 100,000 lines** the regions are right in 0.5 ms instead of 7.9 ms, and in 0.9 instead of 10.3 ms when all is folded. Only the edited lines are read, and only the decorations that are wrong are replaced. See [folding.md](folding.md).
- **After a new line** each region below it is at another line, so all of them are made again. The indentation of the other lines is known.
- **The first reading, and folding one region,** see "Behind upstream for a reason".

### Providers for a text

`language_features`, median of 3 runs. A row of patterns matches one path of 63 characters, or of 290 in 40 folders. "In turn" asks for two texts one after the other, as with two editors beside each other.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| `**/*.dart` | 143.9 | 8.6 | 9.8 | 0.06 | 0.07 |
| `**/lines.dart` | 162.9 | 14.8 | 17.4 | 0.09 | 0.11 |
| `**/view/lines.dart` | 168.1 | 21.4 | 32.7 | 0.13 | 0.19 |
| `**/*.{ts,js,dart}` | 245.4 | 27.2 | 33.8 | 0.11 | 0.14 |
| `**/lib/**/*.dart` | 211.0 | 179.1 | 316.0 | 0.85 | 1.50 |
| `**/src/*/l*.dart` | 198.6 | 178.6 | 315.4 | 0.90 | 1.59 |
| `**/l[a-z]nes.*` | 206.4 | 179.7 | 316.3 | 0.87 | 1.53 |
| no match, `**/test/**/*_test.dart` | 295.4 | 179.2 | 313.1 | 0.61 | 1.06 |
| no match, 3 times `**` in 40 folders | 19565.4 | 765.3 | 1490.6 | 0.04 | 0.08 |
| first match of a new pattern | 25804.6 | 10614.0 | 12039.0 | 0.41 | 0.47 |
| 1 provider, ordered for 1 text | 27.4 | 8.2 | 4.9 | 0.30 | 0.18 |
| 1 provider, has and all for 1 text | 42.1 | 18.0 | 6.7 | 0.43 | 0.16 |
| 1 provider, ordered for 2 texts in turn | 50.6 | 22.9 | 23.5 | 0.45 | 0.46 |
| 1 provider, has and all for 2 texts in turn | 77.0 | 33.1 | 36.1 | 0.43 | 0.47 |
| 1 provider, one more and away again | 36.3 | 23.8 | 36.2 | 0.66 | 1.00 |
| 10 providers, ordered for 1 text | 45.9 | 8.1 | 7.8 | 0.18 | 0.17 |
| 10 providers, has and all for 1 text | 77.0 | 18.2 | 20.1 | 0.24 | 0.26 |
| 10 providers, ordered for 2 texts in turn | 769.5 | 23.1 | 26.8 | 0.03 | 0.03 |
| 10 providers, has and all for 2 texts in turn | 804.4 | 33.3 | 36.2 | 0.04 | 0.05 |
| 10 providers, one more and away again | 41.2 | 23.6 | 36.7 | 0.57 | 0.89 |
| 100 providers, ordered for 1 text | 292.8 | 8.2 | 10.2 | 0.03 | 0.03 |
| 100 providers, has and all for 1 text | 425.6 | 17.8 | 20.0 | 0.04 | 0.05 |
| 100 providers, ordered for 2 texts in turn | 8810.5 | 23.3 | 27.6 | 0.00 | 0.00 |
| 100 providers, has and all for 2 texts in turn | 8819.1 | 33.3 | 37.3 | 0.00 | 0.00 |
| 100 providers, one more and away again | 57.1 | 23.6 | 36.6 | 0.41 | 0.64 |

- A pattern with `*` between other parts was 4 to 9 times as slow on the VM and 8 to 15 times on the web while the port followed all ways again for each path. Now it remembers where each character led.
- Upstream keeps the answer for one text only. The port keeps those for 8.

### Which of many expressions matches first

`regex_scanner`, 25 expressions as a grammar for JavaScript has them, 21 lines of code, on 2026-12-29. Upstream is the wasm of `vscode-oniguruma`.

| | Upstream, Node | Port, AOT | Port, web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| All matches of a line, µs | 20.3 | 1.83 | 2.94 | 0.09 | 0.14 |
| A line of 783 characters, for each, ns | 731.7 | 23.3 | 28.6 | 0.03 | 0.04 |
| A line of 7830 characters, for each, ns | 32.2 | 9.1 | 9.5 | 0.28 | 0.30 |
| A line of 78300 characters, for each, ns | 13.5 | 7.7 | 7.7 | 0.57 | 0.57 |
| Making the scanner and one line, µs | 337 | 388 | 702 | 1.15 | 2.08 |
| Making the scanner and all lines, µs | 763 | 637 | 1085 | 0.84 | 1.42 |

### The scopes of a line by a grammar

`textmate_lines`, a small grammar for a language like JavaScript, a theme of 11 rules and the same 21 lines of code, on 2026-12-29 with `8a1bad3`, Apple M1, 3 runs in turn, load 3 to 4. Upstream is vscode-textmate with the wasm. All rows but the second one have the numbers for the colors in them.

| | Upstream, Node | Port, AOT | Port, web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| The tokens of a line, with their numbers, µs | 18.5 | 2.92 | 4.27 | 0.16 | 0.23 |
| The names of all scopes of a line, µs | 18.8 | 5.55 | 7.36 | 0.29 | 0.39 |
| A new grammar with its first line, µs | 603 | 383 | 746 | 0.64 | 1.24 |
| A new grammar with all lines, µs | 1688 | 855 | 1505 | 0.51 | 0.89 |
| Another theme, for each of the 21 lines, µs | 20.2 | 2.73 | 3.08 | 0.14 | 0.15 |

- **Slower than upstream is only a new grammar with its first line on the web,** by 0.14 ms. Its expressions are read and compiled in Dart when a line reaches them, and Oniguruma does that in C. After the 21 lines the port is ahead there as well. A pack takes this away, see "A grammar from a pack".
- **Another theme** does not go over the text again: the port reads the theme and gives the scopes that it has their new numbers. Upstream has the theme in the states of its lines and has to begin anew. The row has the reading of the theme in it, for only 21 lines. In the 51 files below, with 112392 lines, a theme of VS Code takes 26 ms, and finding the scopes 750 ms (Apple M1 Pro, 3 runs, the mean of 19 themes). An editor has this gain only if it keeps the scopes of its lines, which costs memory.

51 real files in 26 languages, 4.1 MB, with the grammars of VS Code 1.151, ahead of time. This was measured before the port made the numbers for the colors, which upstream has in it. They are not in this repository. The sums are of the medians of 3 runs, in turns with upstream in Node. The ratios are of single files.

| | Upstream, Node | Port, AOT | Ratio | Least | Most |
|---|---:|---:|---:|---:|---:|
| Loading the grammars, ms | 126 | 116 | 0.92 | 0.20 | 1.89 |
| From nothing to the first 60 lines, ms | 1444 | 504 | 0.35 | 0.22 | 0.89 |
| All lines, the first time, ms | 7026 | 1125 | 0.16 | 0.03 | 0.75 |
| All lines again, ms | 3808 | 450 | 0.12 | 0.02 | 0.43 |

- In 17 files the loading alone takes longer, by 3.1 ms at most: the grammar of the file is searched and then parsed as well, and Dart parses JSON slower than V8. The first 60 lines, which a user waits for, are sooner there in each file.
- What an expression needs in a line was worked out with a new set for each character. With shared ones the first lines of CSS, SCSS and HTML came 10 to 15 ms sooner.

### A grammar from a pack

What a pack is stands in [coloring.md](coloring.md). On 2026-12-31, Apple M1 Pro, Node 26.5. Upstream has no packs: its column is always the way by JSON.

The small grammar of `textmate_lines`, 5 runs in turn. The rows by JSON are the control beside the table above, which is of another machine.

| | Upstream, Node | Port, AOT | Port, web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| By JSON: a new grammar with its first line, µs | 607 | 384 | 816 | 0.63 | 1.35 |
| By JSON: a new grammar with all 21 lines, µs | 1713 | 845 | 1721 | 0.49 | 1.00 |
| By a pack: a new grammar with its first line, µs | 605 | 98 | 183 | 0.16 | 0.30 |
| By a pack: a new grammar with all 21 lines, µs | 1670 | 325 | 577 | 0.19 | 0.35 |

The grammars of VS Code 1.151 for 26 languages, each with a real file that is not in this repository: a new registry, the grammar with all that it includes, and the scopes of the first lines. The texts and the packs are in memory before. For each language the median of 7 times in a process, and of 3 processes in turn; the numbers are the sums of all languages, and differed by at most 3% between the processes. All five columns gave the same tokens.

| | Upstream, Node | JSON, AOT | JSON, web | Pack, AOT | Pack, web |
|---|---:|---:|---:|---:|---:|
| With the first line, ms | 255 | 116 | 154 | 19.1 | 31.9 |
| With the first 50 lines, ms | 638 | 208 | 343 | 34.1 | 55.2 |
| TypeScript, 50 lines, ms | 27.4 | 7.97 | 17.2 | 1.07 | 2.31 |
| C++, 50 lines, ms | 123 | 32.1 | 46.7 | 2.84 | 4.85 |
| Markdown, 50 lines, ms | 83.5 | 26.8 | 27.0 | 7.25 | 9.57 |

- **By JSON the port is behind with many small grammars,** though far ahead in the sum. With the first line 10 languages take longer ahead of time, Shell most with 2.06 times, and 16 on the web, Dart most with 4.29 times and 1 ms. With 50 lines it is 1 and 7.
- **By packs it is ahead in all of them with 50 lines:** at most 0.44 times ahead of time and 0.80 on the web, both Makefile. With the first line it is ahead in all of them ahead of time. On the web JSON takes 0.01 ms longer than upstream, and Dart as long.
- **Of the large grammars Markdown gains least,** because 69 grammars that it can include are opened with it.
- **The checksum over the whole pack** takes 0.07 ms for TypeScript ahead of time and 0.05 on the web. For the largest one, 1.6 MB for the C of a platform, it is 0.37 and 0.24 ms.

The memory of the grammars with the first 60 lines, in MB, live on the VM after a full collection:

| | By JSON | By a pack |
|---|---:|---:|
| Dart | 0.30 | 0.26 |
| TypeScript | 3.10 | 0.89 |
| C++ | 12.99 | 2.82 |
| HTML | 3.32 | 2.65 |
| Markdown | 7.25 | 7.86 |
| All 26 languages | 41.4 | 20.6 |

- **Only Markdown takes more:** its packs are kept whole, and most of them are never used in the first lines.
- **Of what a process grows by while it colors, the grammar is the smaller part.** One that colored 51858 lines of TypeScript and dropped the results grew by 36 MB with a pack. With `--new_gen_semi_max_size=1` it was 5 MB: the rest is the room that the VM takes for new objects.
- **The lists of the scanner** for what stands behind a word or blanks were made anew for each kind of character. Now kinds with the same expressions share them, 506 lists in place of 1499 for a file of TypeScript, which is 0.9 MB less. Real files take as long as before. In a case made up for it, with 1000 expressions that differ only at the end of the lists, 400 lines took 169 ms and not 140.

### A large file that a grammar colors

`textmate_typing`, 100000 lines of the code of `textmate_lines` with its grammar and theme. `donaco` with `avide_textmate` stands beside the editor core of VS Code with vscode-textmate and the wasm. It measures a letter, `/*` that makes the rest of the page a comment, Enter with a letter, a paste of 84 lines with its undo, the opening, the tokens and brackets of all lines, and another theme for the page in view and for all lines. After each key it reads what a view reads. A theme is read anew for each change.

On 2026-12-30 with `c7579525`, Apple M1, Node 24, 5 runs in turn, the opening 15, load 2 to 5.

| | Upstream, Node | Port, AOT | Port, web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| Open and show the start, ms | 75.8 | 54.5 | 75.9 | 0.72 | 1.00 |
| Get all tokens and the brackets, ms | 2065 | 419 | 671 | 0.20 | 0.32 |
| Type a letter, µs | 140 | 37.8 | 77.1 | 0.27 | 0.55 |
| Begin a comment, for each of its two keys, µs | 539 | 131 | 237 | 0.24 | 0.44 |
| Enter and a letter, for each key, µs | 362 | 42.8 | 84.6 | 0.12 | 0.23 |
| Paste 84 lines and undo, µs | 2629 | 412 | 731 | 0.16 | 0.28 |
| Another theme, the page in view, µs | 1496 | 334 | 411 | 0.22 | 0.27 |
| Another theme, all lines, ms | 1964 | 333 | 587 | 0.17 | 0.30 |

- The runs of a row differ by up to 9%, but for one of the page with another theme, which took 22% longer than the others ahead of time.
- **The opening on the web is as fast as upstream with Node 24, and was not with Node 26:** 1.13 on an Apple M1 Pro, 72 and 64 ms, 5 runs beside other work. The same text without a letter outside of ASCII was not tried there. Most of this time goes into the tree of the brackets for the whole file, see "Open". The search for letters from right to left was 5% of it before it went through the expression at once.
- **Another theme for all lines** takes a third of a second, spread over the pauses of the program. The page in view has its colors at once. So nothing was done to keep the scopes of the lines, which would cost memory all the time.

### The colors of a new page

On 2026-12-30: Windows 11, 90 Hz, two pixels for each point, Flutter 3.50.3 in profile mode, priority normal, the grammar of TypeScript through `avide_textmate` with its work in the background. A program of its own sent the keys. Three rounds in turns, from the key to the end of the first picture with the colors of the page, in ms. Both sides let the keys through while a file gets its colors, see [view.md](view.md).

| | Before, median and 90% | Now, median and 90% |
|---|---:|---:|
| Ctrl+End, 150 ms after 50000 lines were opened | 67, 72 | 18, 23 |
| Ctrl+End, 0.7 s after 200000 lines were opened | 63, 68 | 17, 32 |
| the pages after it | 64, 69 | 16, 23 |

- **Before, the text came first and its colors 50 ms later.** On the screen the last change for the jump and the pages after it, in the file of 200000 lines, came 67 ms after the key, and comes after 28 now, with the text: 60 keys on each side, 78 and 39 ms in 90%.
- **The frames are not longer.** Of about 4900 frames in that file on each side, with the wheel among them, 99% took less than 5.1 ms to build, and 5.3 before. 14 took longer than 8.3 ms, and 12 before. With PageDown held down or the wheel turning just after the opening of 50000 lines, 117 of 4007 frames took longer than 8.3 ms, and 126 of 4000 before.
- **What it takes itself:** 0.1 ms in the median, 0.3 in 90% and 0.5 in 99% of 930 calls, at most 1.1. After most of them the 50 ms look at the page once more when scrolling rests, as before: above lines with a guess, the state of a TextMate grammar nearly always differs from the one that the guess began with, also where the colors are the same.
- **With a grammar that takes 1 ms for each line** the colors are as late as before, 96 ms after the key on both sides. It ends after 2.0 ms at most, and the 50 ms do the rest. A line that takes 10 ms takes them here too.
- **In a file whose lines all have some indentation** a jump far ahead mostly has its colors at once as well. But the start of the file can change them after the 50 ms.
- **A page of a file that has all its colors already** is on the screen 28 ms after the key, as in VS Code, 60 keys each. VS Code was not measured beside it for a page that has none yet.

### A letter at once on Windows

`ImmediateFrames.isEnabled`, see [view.md](view.md), "Typed text at once, on Windows". On 2026-12-31: Windows 11, 90 Hz, two pixels for each point, Flutter 3.50.3 in release mode, priority normal, a file of TypeScript with 9999 lines and its colors. A program of its own sent the keys and read the screen. Three rounds, in turns and each second one backwards. From the key to the changed pixels in ms, median and 90%:

| | Letters | VS Code | Without | With |
|---|---:|---:|---:|---:|
| letters, nothing else to do | 120 | 33.6, 38.0 | 26.3, 36.6 | 21.4, 26.7 |
| beside 16 programs in the background | 120 | 25.4, 33.9 | 23.4, 30.4 | 18.0, 23.2 |
| beside 16 programs at full speed | 120 | 21.3, 29.1 | 21.1, 27.1 | 14.7, 19.2 |

A window that does nothing but change its color took 15.1, 10.8 and 9.3 in the same rounds. The rest was not measured in VS Code:

| | Letters | Without | With | Pictures | Millions of cycles |
|---|---:|---:|---:|---:|---:|
| letters, 90 ms from one to the next | 180 | 25.9, 34.2 | 20.1, 25.0 | 180, 178 | 2654, 2508 |
| a key held down, each 33 ms | 360 | 24.7, 31.0 | 18.4, 23.2 | 359, 360 | 3261, 2943 |
| letters each 7 ms | 900 | 21.4, 31.2 | 21.1, 31.1 | 435, 451 | 4825, 4847 |
| two editors with the same text | 180 | 27.4, 37.4 | 21.7, 27.3 | 179, 180 | 4688, 4567 |
| two Backspaces and a letter in one go, as UniKey sends them | 120 | 29.9, 49.7 | 29.9, 42.7 | 177, 167 | 2147, 2209 |
| beside an animation | 180 | 22.5, 28.5 | 22.7, 29.6 | 180, 180 | 11665, 11296 |
| a page | 60 | 28.7, 37.4 | 27.7, 36.8 | | 1379, 1531 |

- **No letter was lost:** each picture shows how many letters the text has, and this number was read from the screen. It never went back, and in the end it was that of the letters sent. A picture is one whose number is new. The cycles are those of the whole process for each round, and in the first six rows the program also wrote down its frames.
- **Letters take no more, and a page a little:** for the letters each 90 ms and for the key held down the cycles were less in each round. A page took more in each round, 1427, 1436 and 1729 against 1348, 1388 and 1401, as each one within 10 seconds of a letter brings a begin without a picture. The other rows differ by less than from one round to the next.
- **At rest,** with a cursor that blinks: 1029 million cycles in 15 seconds without, and 1025 with, three rounds. In the first 10 seconds after a letter it takes 14% more, 960 against 839 in 12 seconds, for the begins without a picture. That is less than half a percent of one core. Before it ended after 10 seconds, it was always so.
- **The wheel, just after a key was held down:** 54.9 pictures a second without, and 55.9 with, for 9799 and 9871 million cycles, 10 times 5 seconds each.
- **With a place that something else takes,** see the limits in [view.md](view.md), so that the engine drops the picture: with a cursor that blinks one letter came after 0.57 seconds, and without one after 1.28. Then nothing was drawn at once any more, and all later letters came as without it. This is a fault made on purpose.

**Several windows and UniKey,** the same day and machine, before it was on by default. Two windows are two processes. Three rounds, and five of ten runs for the changing size:

| | Letters | Without | With |
|---|---:|---:|---:|
| the other window is still | 180 | 25.1, 32.8 | 18.7, 23.7 |
| the other window shows an animation | 180 | 25.7, 33.4 | 21.2, 26.7 |
| the other window scrolls | 180 | 25.3, 32.6 | 18.6, 24.2 |
| a click into the other window between letters, first window | 139, 141 | 29.5, 52.0 | 22.2, 54.6 |
| the same, second window | 140, 137 | 28.5, 59.6 | 20.7, 55.0 |
| windows that cover each other in turns | 88, 90 | 27.9, 65.4 | 26.1, 66.9 |
| minimized and restored between letters | 144 | 25.9, 33.6 | 21.0, 27.5 |
| the window moves | 180 | 24.8, 31.2 | 18.1, 23.4 |
| the size changes each 33 ms | 1600 | 45.3, 78.1 | 46.1, 77.6 |
| UniKey, Telex, letters at an uneven pace | 612 | 24.7, 32.6 | 18.8, 29.7 |
| UniKey, letters each 30 ms | 612 | 23.2, 30.6 | 18.8, 28.5 |
| UniKey, corrected with Backspace | 312 | 24.1, 33.0 | 20.7, 33.5 |
| UniKey, English words that it gives back | 339 | 24.9, 33.3 | 18.2, 28.2 |
| UniKey, letters each 8 ms | 587, 585 | 19.6, 28.0 | 19.2, 27.7 |

- **No letter was lost.** The letters sent were in the text and on the screen in each run. The one exception: of 30 letters, each followed by a minimized window within 35 ms, one did not reach the text, in each round and both ways. It went away with the focus of the window.
- **UniKey:** the text was the same with and without in every case. It sends Backspaces and letters for one key, so the text has states in between for a moment. None of about 1300 was drawn at once. The ordinary pictures show some, 107 with and 111 without.
- **While the size changes** nothing is drawn at once, and nothing is won. A picture with the letter before it came back for about 15 ms in 3 of 52 runs with and in 1 of 51 without. In the three, nothing had been drawn at once for 0.4, 1.2 and 2.5 seconds, so it comes with the ordinary pictures.
- **Not measured:** another graphics card, 120 or 144 Hz, a remote desktop.
