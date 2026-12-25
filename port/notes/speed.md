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

- **`String.fromCharCodes` of a part of a `Uint16List` is slow on the web:** 1145 ns for 25 characters, against 5 ns for a substring. The SDK goes through `skip` and `take` and checks each character. Only `Uint8List` and plain lists have a short way. On the VM it takes 123 ns, a substring 14 ns. To read a text of 1000 characters from the bytes of a change took 15.7 µs on the web and 5.8 on the VM. Through a `Uint8List`, if all characters have one byte, it takes 6.1 and 1.0. With other characters a plain list takes 6.4 µs on the web, but 5.8 on the VM, where a `Uint16List` takes 4.2. That is with such a character near the start: up to the first one the text is read twice.
- **`+` of two strings is a call into the runtime on the VM,** 50 to 70 ns. `StringBuffer.write` takes 14 ns, but `toString` copies.
- **A line in several pieces is joined by copying on the VM.** V8 only links the parts. The cost is linear: each part is copied out of its buffer, `StringBuffer` keeps the parts, and `toString` copies them once more into the line. A list of code units of the known length would save one copy, but making a string of it costs more than that: 123 ns for 25 characters. For 3 parts `StringBuffer` takes 125 ns, `List.join` 72 ns and `+` 105 ns on the VM; on the web 10, 105 and 9 ns. `+` is faster for 2 or 3 parts but quadratic in their number, so that the port keeps `StringBuffer`.
- **An iteration with `sync*` is slow on both.** An iterator class of its own for `LiveMap` took the row "map with 2" from 132 to 69 ns on the VM and from 139 to 99 ns on the web.
- **A view of a typed list is slow to make on the web.** To write and read a text change made six of them, and took 571 ns; with fewer it takes 339 ns.
- **`%` on numbers from 2^31 on is slow on the web,** more than twice as long as a division, a product and a difference.
- **A typed list is slow to allocate on the web.** With two of them for each line, to add the semantic tokens took 515 ns in one run, with one 190 ns. On the VM a list that grows and closures are the slow part: 344 ns, and 141 ns without them.
- **`-x` is `-0` for 0 on the web,** a floating-point number. V8 then keeps the field that it is added to as one, for all objects of the class. In the interval tree one such place made filling a tree of 30000 nodes take almost twice as long. Write `0 - x`.

## Behind upstream for a reason

- **Edited lines, ahead of time:** a line that was edited in one place has 2 or 3 pieces. To find and join it takes 1.6 times as long as upstream in a large file and 2.8 times in one of 100 lines, and 1.4 to 1.6 times with reading its characters in the small one. This is the copy above. On the web such a line takes 1.3 times as long in the small file and less than upstream in the large one. A line that nobody edited is read faster than upstream.
- **To fire an event, ahead of time:** 3 to 5 ns more for each listener. The call of a closure is not inlined, and the value is checked against the type of the listener, because emitters of different types may share a queue.
- **Stores and maps of disposables:** the port has a list with a hash table, and a map with a linked list, where upstream has the `Set` and the `Map` of V8. A store with 2 elements is as fast as upstream on the web. One with 100 takes 1.5 to 1.6 times as long on the VM, and a map with 2, which has to allocate an entry for each key, 1.8 times on the VM and 2.6 times on the web. The collections of Dart cannot change while something iterates over them.
- **To compress a character into the change before it:** 2.5 to 2.9 times as long as upstream on the VM and 1.7 times on the web, that is 40 to 120 ns more. The VM copies each part, and `+` is a call into the runtime. Typing, an input method and deleting backwards do not take this way any more, see [model.md](model.md); what is left are edits in other places of one undo element.
- **To push an element onto the undo stack:** 23 to 29 ns more on the VM, 14 to 19 ns on the web, once for each step of the undo stack. An element is an object with two lists.
- **To write tokens and read them:** 1.7 times as long on the web, where each line needs a view, see above.
- **Regular expressions of the VM** are 5 to 16 times slower than those of V8. This is seen in the brackets that have letters, in each search of the text model with an expression (4 to 11 times as long), in one without regard to case, and in the word at a position (3 times).

Slower than it was in the port, but not than upstream: `getCharCode` takes 161 ns instead of 67 ns for a character among those typed since the last read, because it joins them. Only the part typed last is read as it is. Upstream takes about 1300 ns.

## Open

For a round at the end of stage 3, on a text model with real tokens and brackets. The tables have the numbers. What is behind by more than 5% comes first here if a user waits for it.

- **The next match of a text, on the VM,** in the piece tree alone, 1.6 to 2.1 times as long as upstream in a large file and up to 3.8 times in 100 lines. Through the text model it takes as long as upstream. What is left has no profile yet. The search uses a `RegExp` also for a plain text.
- **An expression in a piece of the text buffer, on the VM:** the rest of the piece is still copied for each search, 37 µs in 10000 lines and 250 µs in 100000. An expression can see where its text ends. Nothing in the editor searches for the next match this way: `TextModel` goes line by line for an expression, or, as upstream, copies the rest of the text for one over several lines.
- **A search in one very long line** copies the rest of the line, on the VM.
- **The tokenization in the background, on the web,** as long as the view package does not set `setTimeout0`. In Chrome the port takes 945 to 1052 ms for 100000 lines with nested timers, and 161 to 168 ms with a message to a `MessageChannel` in their place: about 140 steps, each of which waits for 5 ms. Upstream posts a message too, but was not measured in Chrome. Measured on 2026-12-24 with other work on the machine, 4 runs of each in turn.
- **To type, on the web,** takes 8 to 14% longer since the tokens and the fonts follow each edit, though the text of `text_model` has no tokenizer. It is still faster than upstream, and does not grow with the file. 3 runs in turn, before and after, in 10000 lines: type 100 characters and undo them 902 and 1020 ns (upstream 1195), with an input method 1777 and 1911 (2404). In 100 lines: 876 and 996 (1049), 1724 and 1866 (2134). On the VM it is at most 2%. No profile yet.
- **Opening a large file** has no row in `text_model` yet: 100000 lines, and one file with a single very long line. A user notices this first.
- **To replace all decorations,** 1.2 to 1.4 times as long on the VM and 1.1 to 1.2 times on the web. To fill the interval tree takes 1.2 to 1.3 times as long on both sides, and this is a part of it. No profile yet since the searches are without recursion.
- **To undo and redo,** and on the VM to get the last element of the undo stack.
- **The first tree of brackets of a file without tokens:** 1.4 to 1.5 times as long on the VM, 58 ms for 100000 lines, and 1.1 to 1.2 times on the web. The entry below is a part of it.
- **The parser of brackets in a small file, on the VM,** 1.3 times as long. It makes a growing list for each pair of brackets. Idea: one list for the whole parser, of which each level uses the end, and `concat23Trees` and `concat23TreesOfSameHeight` get the place where to start. This was written and passes the tests of the brackets, but was not compared with upstream at random and not measured. Before that, look at a profile with real tokens.
- **The chain of deriveds, on the web,** 1.1 times as long. What is left are the iterators over the observers, mostly over a single one. `LiveSet.only` in their place would be wrong: an observer that is added during the loop has to hear of the change as well. First measure what could be gained at most.
- **What a view of 50 lines asks for, on the VM** (`view_lines`, one run on 2026-12-25). Its decorations take 1.4 times as long as upstream after a scroll with 50 of them, 2.3 µs in total, and 1.8 times with 1000, 47 µs. After an edit it is 1.3 times on both platforms. Most of it is one look into the map of the places in the view for each decoration. The segments of a line with 200 decorations take 1.9 times as long, 87 µs, and with 8 less than upstream. 1000 zones of the overview ruler in another height take 1.8 times as long, 58 µs for each step of a resize. The decorations of 3 injected texts take 1.7 times as long on the web, 40 ns more for each such line. No profile yet of the last three: the segments, the zones and the injected texts.
- **Other questions about brackets, on the VM:** the first tree with tokens takes 1.1 to 1.2 times as long. In 100 lines, to match a bracket takes 1.2 times and to find the next and the last one 1.1 times.
- **The guides of the indentation:** 1.2 to 1.5 times as long. On the VM each line is copied to read its first characters, see [model.md](model.md). It needs a new member of the text buffer. Not looked at on the web.
- **To ask for brackets on the web:** up to 1.9 times as long, 1 to 7 µs more for each question. Typing with brackets is faster than upstream in total. No profile yet.
- **The colors of brackets, on the web:** 1.1 times as long for the 50 lines that a view shows, 2 µs, and 1.1 to 1.25 times line by line. It does not grow with the file. The profile, line by line in 100 lines, puts it into the walk through the tree of brackets, `_BracketCollector`: about 46 µs against 33 in upstream, and all else takes as long as there. Seen in the walk: a hash table for each question with the texts of the open brackets (10% of the whole time), the division that takes a `Length` apart (6%), and the check of a cast to `ClosingBracketKind` (3%).
- **Brackets in a text of more than 5 million characters,** which has no tree: 3 to 5 times as long on the VM. For the brackets around a position it is 5 times on the web too, 4 µs for each question. The search uses the regular expressions of `RichEditBrackets`.
- **To type in a line with tokens, on the VM:** 1.6 to 1.9 times as long for the store alone, 27 to 32 ns. With the tokenizer, which each such character needs, the port takes less time than upstream; see "Tokenization". Measure the whole path of an edit again when the tokenizer and the brackets hang in it: the rows of `text_model` have neither.
- **To select with the cursors, and to move them down and up, on the VM:** 1.2 and 1.1 times as long, 0.1 to 0.2 µs more for each cursor and key. It does not grow with the file. On the web both take 0.92 to 1.01 times as long, and the moves to the side and by words take 0.77 to 1.04 times as long on both. In the profile of selecting on the web most of the time goes into the length of a line in the piece tree and into the tracked range. Ideas for the text model: a valid position without a new object for the clamped one, and the character beside a cursor without the text of its line.
- **To select columns:** 1.15 times as long on the VM and 1.11 on the web, 0.1 µs for a line. No profile yet.
- **The automatic indentation, on the VM:** a bracket that is typed takes 1.1 times as long as upstream and the good indentation of a line 1.6, that is 2 to 7 µs more for a key; Enter takes 0.8 in short lines. To look for white space at the end of a line takes 1.5 times as long (47 and 31 ns). On the web the port needs 0.14 to 0.21 of the time for the first three, and as long as upstream for the last. To indent and outdent a line takes 1.1 times as long on both. The regular expressions of the language are the likely reason, see above, but there is no profile yet. `indentation`, 3 runs, load 4.7. Typing as a whole is faster than upstream in short lines, see "Typing", and for Enter in long ones the next entry.
- **Enter in a long line, on the VM,** with rules as those of TypeScript: 2.5 times as long as upstream with 2000 characters, 216 instead of 88 µs for each key of the row. To type a letter or a bracket there is not slower. The reason is the expressions of the language, which the port cannot change: on such a line `increaseIndentPattern` takes 168 µs (V8: 11), `indentNextLinePattern` 280 (23) and `decreaseIndentPattern` 44 (7). They run on the line of the cursor, and the second one again for the line above. That is about 0.77 of the 0.86 ms that one round of the row takes. It took 3.2 times as long before the line above was asked only for what counts. On the web Enter takes 0.42 times as long. To keep the results for a line does not help: no rule is asked twice about the same text for one Enter, and the next Enter has a line with another text. Only the benchmark, which presses Enter in the same line again, would look better.
- **To type a bracket in a large file, on the web:** as fast as upstream, 0.98 times as long with the other rows and 1.03 to 1.06 times alone. In a profile 43% of the time go into bringing the tree of the brackets up to date, upstream 30%. To join its parts without casts gained only 1% and was taken back.
- **To delete a character with one cursor, on the web:** 0.97 to 1.05 times as long as upstream with the other rows, and 1.2 to 1.3 times alone. It was 1.24 to 1.29 and 1.36 to 1.48. It does not grow with the file, and with 1000 cursors it takes 0.78 times as long. In the profile 0.6 of 6.9 µs go into the hash table with the ids of the decorations: each key tracks the selection under a new id, as upstream.

Not about the speed of the port: a fault in a red-black tree often makes a circle or a loop without an end, and `mutate.dart` then waits for its limit. For `rb_tree_base.dart` these are 64 of 122 faults. A check of the invariants of the tree, turned on in the tests, would find them at once. Upstream has `assertTreeInvariants`.

## Measurements

2026-12-24, Apple M1 Pro with 8 cores and 32 GB, macOS, 3 runs in turn unless a table says otherwise. The load is the average of one minute. Nanoseconds for each operation; the last two columns are the port divided by upstream. Each table is from the state after the last change of its subject.

### Text buffer, before the change of the change buffer

`text_buffer`, load 3.24 before and 3.15 after, spread up to 10%.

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

`text_buffer`, 5 runs in turn, load 2.30 before and 3.14 after, spread up to 17%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| type 100000 characters and read | 2997.9 | 476.1 | 365.0 | 0.16 | 0.12 |
| 100 lines: open, for each line | 92.5 | 86.9 | 95.0 | 0.94 | 1.03 |
| 100 lines: type in one place | 277.9 | 293.2 | 232.2 | 1.06 | 0.84 |
| 100 lines: type and read the line | 609.2 | 606.6 | 649.1 | 1.00 | 1.07 |
| 100 lines: edit in scattered places | 623.3 | 679.3 | 577.6 | 1.09 | 0.93 |
| 100 lines: read all lines | 79.9 | 307.0 | 145.1 | 3.84 | 1.82 |
| 100 lines: read all characters | 222.6 | 352.9 | 286.0 | 1.59 | 1.28 |
| 100 lines: read scattered lines | 112.4 | 311.3 | 150.7 | 2.77 | 1.34 |
| 100 lines: read the edited lines | 116.4 | 319.7 | 156.6 | 2.75 | 1.35 |
| 100 lines: read scattered characters | 253.6 | 348.6 | 283.3 | 1.37 | 1.12 |
| 100 lines: offset to position and back | 92.3 | 94.9 | 92.1 | 1.03 | 1.00 |
| 100000 lines: open, for each line | 119.5 | 91.1 | 128.6 | 0.76 | 1.08 |
| 100000 lines: type in one place | 329.7 | 340.0 | 277.8 | 1.03 | 0.84 |
| 100000 lines: type and read the line | 705.1 | 707.9 | 733.2 | 1.00 | 1.04 |
| 100000 lines: edit in scattered places | 916.6 | 824.5 | 729.2 | 0.90 | 0.80 |
| 100000 lines: read all lines | 33.3 | 52.5 | 41.0 | 1.58 | 1.23 |
| 100000 lines: read all characters | 121.5 | 91.3 | 128.3 | 0.75 | 1.06 |
| 100000 lines: read scattered lines | 187.7 | 122.0 | 108.5 | 0.65 | 0.58 |
| 100000 lines: read the edited lines | 184.5 | 293.0 | 165.8 | 1.59 | 0.90 |
| 100000 lines: read scattered characters | 278.1 | 163.8 | 196.9 | 0.59 | 0.71 |
| 100000 lines: offset to position and back | 245.4 | 171.8 | 165.4 | 0.70 | 0.67 |

### Disposables and events

`disposables`, 5 runs in turn, load 4.85 before and 8.16 after, spread up to 9%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| store with 2: add all and dispose | 37.0 | 41.7 | 35.7 | 1.13 | 0.96 |
| store with 2: delete one and add it | 28.9 | 27.4 | 30.0 | 0.95 | 1.04 |
| map with 2: set all and clear | 38.6 | 68.5 | 98.9 | 1.77 | 2.56 |
| store with 100: add all and dispose | 31.0 | 47.0 | 38.0 | 1.52 | 1.23 |
| store with 100: delete one and add it | 37.1 | 59.2 | 51.2 | 1.60 | 1.38 |
| map with 100: set all and clear | 34.0 | 67.5 | 44.6 | 1.99 | 1.31 |
| store with 10000: add all and dispose | 42.8 | 66.0 | 44.1 | 1.54 | 1.03 |
| store with 10000: delete one and add it | 77.4 | 84.8 | 64.0 | 1.10 | 0.83 |
| map with 10000: set all and clear | 64.6 | 88.2 | 41.5 | 1.37 | 0.64 |
| emitter with 1: listen and dispose | 106.8 | 82.8 | 96.0 | 0.78 | 0.90 |
| emitter with 1: fire, for each listener | 6.4 | 10.3 | 6.4 | 1.61 | 1.00 |
| emitter with 3: listen and dispose | 96.8 | 62.5 | 76.2 | 0.65 | 0.79 |
| emitter with 3: fire, for each listener | 8.1 | 13.0 | 6.6 | 1.60 | 0.81 |
| emitter with 1000: listen and dispose | 124.6 | 78.7 | 74.0 | 0.63 | 0.59 |
| emitter with 1000: fire, for each listener | 6.6 | 9.3 | 6.6 | 1.41 | 1.00 |

### Undo

`undo`, 5 runs in turn, load 8.16 before and 2.28 after, spread up to 5%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 10 elements: push | 40.7 | 69.5 | 59.6 | 1.71 | 1.46 |
| 10 elements: undo all and redo all | 70.7 | 110.0 | 89.9 | 1.56 | 1.27 |
| 10 elements: get the last one | 10.1 | 21.1 | 9.7 | 2.09 | 0.96 |
| 1000 elements: push | 35.9 | 58.8 | 49.8 | 1.64 | 1.39 |
| 1000 elements: undo all and redo all | 69.2 | 96.7 | 86.2 | 1.40 | 1.25 |
| 1000 elements: get the last one | 10.7 | 21.2 | 9.6 | 1.98 | 0.90 |
| type 10 characters into one change | 58.7 | 146.1 | 98.8 | 2.49 | 1.68 |
| type 1000 characters into one change | 63.3 | 181.7 | 106.8 | 2.87 | 1.69 |
| edit 10 scattered places in one element | 139.5 | 255.8 | 237.1 | 1.83 | 1.70 |
| edit 1000 scattered places in one element | 13164.2 | 16900.5 | 17740.0 | 1.28 | 1.35 |
| join 1000 changes with 1000 others | 57.2 | 69.4 | 75.9 | 1.21 | 1.33 |
| write 1000 changes and read them | 234.2 | 99.4 | 339.2 | 0.42 | 1.45 |

### Observables

`observables`, 5 runs in turn, load 2.42 before and 2.30 after, spread up to 15%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| deriveds of one source | 248.4 | 234.9 | 185.7 | 0.95 | 0.75 |
| chain of deriveds | 184.8 | 185.4 | 207.6 | 1.00 | 1.12 |
| sources in a transaction | 127.4 | 108.0 | 85.2 | 0.85 | 0.67 |
| autoruns of one source | 152.6 | 107.2 | 110.2 | 0.70 | 0.72 |
| deriveds observed and left | 256.8 | 262.4 | 265.9 | 1.02 | 1.04 |
| reads of a known value | 8.3 | 4.1 | 5.1 | 0.49 | 0.61 |

### Tokens

`tokens`, 3 runs in turn, load 2.75 before and 2.31 after, spread up to 7%. Breaking a line does not grow with the file any more: before the list with a gap, see [model.md](model.md), it took 13644 ns ahead of time and 6357 ns on the web in 10000 lines. To set the tokens and to type take up to 12 ns more than before it, since the lines are found through their numbers.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: set the tokens | 65.2 | 37.5 | 57.0 | 0.58 | 0.87 |
| 100 lines: get the tokens and read them | 56.5 | 48.2 | 51.5 | 0.85 | 0.91 |
| 100 lines: find the token of each character | 9.1 | 6.1 | 6.6 | 0.67 | 0.73 |
| 100 lines: type and delete a character | 37.3 | 69.5 | 30.6 | 1.86 | 0.82 |
| 100 lines: break and join a line | 141.6 | 35.5 | 39.8 | 0.25 | 0.28 |
| 100 lines: write the tokens and read them | 72.9 | 74.4 | 127.7 | 1.02 | 1.75 |
| 100 lines: add the semantic tokens | 221.5 | 116.7 | 176.4 | 0.53 | 0.80 |
| 100 lines: type among semantic tokens | 4.8 | 4.7 | 5.7 | 0.98 | 1.19 |
| 10000 lines: set the tokens | 76.3 | 37.9 | 55.0 | 0.50 | 0.72 |
| 10000 lines: get the tokens and read them | 51.5 | 48.0 | 51.4 | 0.93 | 1.00 |
| 10000 lines: find the token of each character | 10.4 | 6.1 | 6.6 | 0.59 | 0.63 |
| 10000 lines: type and delete a character | 42.0 | 69.0 | 32.0 | 1.64 | 0.76 |
| 10000 lines: break and join a line | 4802.9 | 34.5 | 41.9 | 0.01 | 0.01 |
| 10000 lines: write the tokens and read them | 72.0 | 93.1 | 121.5 | 1.29 | 1.69 |
| 10000 lines: add the semantic tokens | 274.9 | 142.7 | 189.2 | 0.52 | 0.69 |
| 10000 lines: type among semantic tokens | 4.5 | 4.2 | 5.2 | 0.93 | 1.16 |

### Tokenization

`tokenization`, 3 runs in turn, load 4.06 before and 2.75 after, spread up to 7%. The tokenizer of the benchmark gives each line the same 8 tokens and takes next to no time, so that the rows show the work around a tokenizer: the states of the lines, the store of the tokens and what of them has to be made again. Each change is followed by the tokenization of what it made invalid. "Many places" are 50 in 100 lines and 1000 in the others, changed one after the other before the tokenization.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: tokenize from the start, for each line | 200.7 | 99.2 | 144.8 | 0.49 | 0.72 |
| 100 lines: type and delete a character | 340.6 | 304.8 | 330.2 | 0.89 | 0.97 |
| 100 lines: break and join a line | 984.4 | 352.0 | 695.4 | 0.36 | 0.71 |
| 100 lines: the same near the start and the end in turn | 991.4 | 382.5 | 772.3 | 0.39 | 0.78 |
| 100 lines: type and delete in many places | 392.4 | 255.8 | 292.0 | 0.65 | 0.74 |
| 100 lines: break and join in many places | 1059.0 | 419.0 | 817.1 | 0.40 | 0.77 |
| 10000 lines: tokenize from the start, for each line | 241.3 | 99.2 | 132.5 | 0.41 | 0.55 |
| 10000 lines: type and delete a character | 362.6 | 300.5 | 318.3 | 0.83 | 0.88 |
| 10000 lines: break and join a line | 10909.6 | 350.2 | 699.5 | 0.03 | 0.06 |
| 10000 lines: the same near the start and the end in turn | 10755.2 | 2395.4 | 2942.9 | 0.22 | 0.27 |
| 10000 lines: type and delete in many places | 1898.9 | 248.4 | 304.9 | 0.13 | 0.16 |
| 10000 lines: break and join in many places | 15411.6 | 1607.3 | 1633.4 | 0.10 | 0.11 |
| 100000 lines: tokenize from the start, for each line | 377.7 | 158.6 | 261.8 | 0.42 | 0.69 |
| 100000 lines: type and delete a character | 359.4 | 301.4 | 321.9 | 0.84 | 0.90 |
| 100000 lines: break and join a line | 113613 | 354.2 | 734.0 | 0.00 | 0.01 |
| 100000 lines: the same near the start and the end in turn | 167412 | 33894 | 35062 | 0.20 | 0.21 |
| 100000 lines: type and delete in many places | 2053.7 | 269.8 | 320.1 | 0.13 | 0.16 |
| 100000 lines: break and join in many places | 157908 | 1827.4 | 1871.8 | 0.01 | 0.01 |

### Brackets

`bracket_pairs`, 5 runs in turn, load 2.45 before and 3.35 after, spread up to 16%, except for the row "parse after typing" of 100 lines on the web, which went from 3859 to 4807 ns. Measured without the other rows, 9 runs, it takes 3556 ns, 1.01 times as long as upstream.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: read the tokens | 77.8 | 92.2 | 57.4 | 1.19 | 0.74 |
| 100 lines: parse tokens | 22.1 | 29.0 | 29.7 | 1.31 | 1.34 |
| 100 lines: parse after typing | 3523.7 | 3728.4 | 4758.9 | 1.06 | 1.35 |
| 10000 lines: read the tokens | 78.2 | 91.8 | 57.5 | 1.17 | 0.74 |
| 10000 lines: parse tokens | 32.4 | 30.2 | 34.5 | 0.93 | 1.06 |
| 10000 lines: parse after typing | 6229.0 | 5909.1 | 6668.8 | 0.95 | 1.07 |

### Brackets and guides of a text model

`brackets_and_guides`, 3 runs in turn, load 5.98 before and 2.45 after, spread up to 15%. The window has 50 lines.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: make the tree without tokens, for each line | 310.2 | 477.6 | 359.2 | 1.54 | 1.16 |
| 100 lines: make the tree with tokens, for each line | 682.6 | 814.6 | 607.3 | 1.19 | 0.89 |
| 100 lines: type and delete a character | 13156.1 | 1501.3 | 1771.1 | 0.11 | 0.13 |
| 100 lines: type, delete and read the brackets | 35825.2 | 16400.5 | 23569.5 | 0.46 | 0.66 |
| 100 lines: the brackets of 50 lines | 10575.4 | 8497.0 | 14427.5 | 0.80 | 1.36 |
| 100 lines: the pairs of 50 lines | 8206.2 | 8655.0 | 14509.7 | 1.05 | 1.77 |
| 100 lines: match a bracket | 1007.4 | 1239.8 | 1909.2 | 1.23 | 1.90 |
| 100 lines: the brackets around a position | 1075.4 | 1017.7 | 1721.0 | 0.95 | 1.60 |
| 100 lines: the next and the last bracket | 1127.4 | 1258.7 | 1451.4 | 1.12 | 1.29 |
| 100 lines: the guides of the indentation of 50 lines | 2410.5 | 3138.5 | 3194.1 | 1.30 | 1.33 |
| 100 lines: the active guide of the indentation | 427.0 | 659.3 | 634.5 | 1.54 | 1.49 |
| 100 lines: the guides of the brackets of 50 lines | 25429.5 | 27138.8 | 30218.3 | 1.07 | 1.19 |
| 100 lines: match a bracket without a tree, for each line | 185.8 | 668.4 | 236.8 | 3.60 | 1.27 |
| 100 lines: the brackets around, without a tree | 721.4 | 3925.2 | 3824.3 | 5.44 | 5.30 |
| 10000 lines: make the tree without tokens, for each line | 314.6 | 478.1 | 352.2 | 1.52 | 1.12 |
| 10000 lines: make the tree with tokens, for each line | 747.7 | 812.5 | 636.6 | 1.09 | 0.85 |
| 10000 lines: type and delete a character | 9301.0 | 1488.5 | 1995.3 | 0.16 | 0.21 |
| 10000 lines: type, delete and read the brackets | 39423.2 | 18755.0 | 28315.4 | 0.48 | 0.72 |
| 10000 lines: the brackets of 50 lines | 12395.2 | 8387.0 | 15095.5 | 0.68 | 1.22 |
| 10000 lines: the pairs of 50 lines | 10564.7 | 8690.2 | 16060.5 | 0.82 | 1.52 |
| 10000 lines: match a bracket | 1458.9 | 1337.6 | 2336.9 | 0.92 | 1.60 |
| 10000 lines: the brackets around a position | 1533.1 | 1131.2 | 2059.6 | 0.74 | 1.34 |
| 10000 lines: the next and the last bracket | 1668.7 | 1635.1 | 1889.0 | 0.98 | 1.13 |
| 10000 lines: the guides of the indentation of 50 lines | 2670.4 | 3109.7 | 3205.9 | 1.16 | 1.20 |
| 10000 lines: the active guide of the indentation | 455.4 | 658.7 | 644.1 | 1.45 | 1.41 |
| 10000 lines: the guides of the brackets of 50 lines | 27814.9 | 27108.8 | 31337.6 | 0.97 | 1.13 |
| 10000 lines: match a bracket without a tree, for each line | 212.3 | 684.4 | 241.6 | 3.22 | 1.14 |
| 10000 lines: the brackets around, without a tree | 792.8 | 3911.3 | 3858.0 | 4.93 | 4.87 |
| 100000 lines: make the tree without tokens, for each line | 407.0 | 583.2 | 451.7 | 1.43 | 1.11 |
| 100000 lines: make the tree with tokens, for each line | 863.9 | 1027.2 | 758.5 | 1.19 | 0.88 |
| 100000 lines: type and delete a character | 8271.0 | 1478.8 | 2023.8 | 0.18 | 0.24 |
| 100000 lines: type, delete and read the brackets | 39795.2 | 18938.1 | 28588.5 | 0.48 | 0.72 |
| 100000 lines: the brackets of 50 lines | 12439.0 | 8415.1 | 15103.0 | 0.68 | 1.21 |
| 100000 lines: the pairs of 50 lines | 10908.8 | 8704.5 | 16288.0 | 0.80 | 1.49 |
| 100000 lines: match a bracket | 1574.1 | 1436.2 | 2408.0 | 0.91 | 1.53 |
| 100000 lines: the brackets around a position | 1643.9 | 1128.4 | 2135.5 | 0.69 | 1.30 |
| 100000 lines: the next and the last bracket | 1823.8 | 1706.2 | 1997.0 | 0.94 | 1.09 |
| 100000 lines: the guides of the indentation of 50 lines | 2668.5 | 3082.4 | 3218.8 | 1.16 | 1.21 |
| 100000 lines: the active guide of the indentation | 454.4 | 651.7 | 635.9 | 1.43 | 1.40 |
| 100000 lines: the guides of the brackets of 50 lines | 28148.3 | 27146.4 | 31550.3 | 0.96 | 1.12 |
| 100000 lines: match a bracket without a tree, for each line | 207.1 | 684.5 | 248.9 | 3.31 | 1.20 |
| 100000 lines: the brackets around, without a tree | 792.5 | 3897.9 | 3819.4 | 4.92 | 4.82 |

The colors of the brackets of 50 lines. A view asks for all that it shows at once; a hover, the light bulb and the inlay hints ask for a single line. 3 runs in turn, load 3.9 before and 8.1 after, spread up to 16% for upstream and 5% for the port:

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: at once | 21597.9 | 10516.9 | 23565.5 | 0.49 | 1.09 |
| 100 lines: line by line | 57499.6 | 33831.4 | 72023.9 | 0.59 | 1.25 |
| 10000 lines: at once | 22435.8 | 10485.7 | 24307.8 | 0.47 | 1.08 |
| 10000 lines: line by line | 75317.2 | 36341.5 | 82942.0 | 0.48 | 1.10 |
| 100000 lines: at once | 22487.4 | 10497.9 | 24867.0 | 0.47 | 1.11 |
| 100000 lines: line by line | 79860.0 | 36750.3 | 87072.3 | 0.46 | 1.09 |

Before, each line asked three times whether the text is short enough for a tree, which reads the length of the whole text. Line by line that took 1.27 to 1.50 times as long as upstream on the web, and 0.60 to 0.78 on the VM. Now it asks once, and a second time only after the text has changed.

### Decorations

`interval_tree`, 5 runs in turn, load 2.06 before and 3.04 after, spread up to 23%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 decorations: insert, resolve and delete | 53.5 | 65.8 | 65.6 | 1.23 | 1.23 |
| 100 decorations: type and delete a character | 232.5 | 176.0 | 147.7 | 0.76 | 0.64 |
| 100 decorations: search 1000 characters | 433.5 | 338.6 | 267.6 | 0.78 | 0.62 |
| 100 decorations: get all | 9.4 | 7.3 | 6.3 | 0.78 | 0.67 |
| 30000 decorations: insert, resolve and delete | 229.8 | 270.8 | 290.9 | 1.18 | 1.27 |
| 30000 decorations: type and delete a character | 411.7 | 287.2 | 248.7 | 0.70 | 0.60 |
| 30000 decorations: search 1000 characters | 853.1 | 514.0 | 436.1 | 0.60 | 0.51 |
| 30000 decorations: get all | 11.1 | 12.3 | 8.3 | 1.11 | 0.75 |

### Text model

From before the tokens followed each edit; what they add is under "Open". `text_model`, 5 runs in turn, load 5.1 before, just after a build, and 2.6 after, spread up to 7%. What types starts with a new model after a fixed number of rounds, because upstream needs more for each character the more was typed before. Upstream also has its parts for tokens and brackets, which do little for a text without a language. "Among Vietnamese" types ASCII in a file with Vietnamese comments. The input method puts every second character in the place of the one before, `ê` in that of `e`.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: type 100 characters and undo them | 1061.4 | 781.5 | 881.0 | 0.74 | 0.83 |
| 100 lines: type 100 characters among Vietnamese and undo | 1058.2 | 771.4 | 865.5 | 0.73 | 0.82 |
| 100 lines: type 100 Vietnamese characters and undo | 1304.7 | 797.4 | 894.7 | 0.61 | 0.69 |
| 100 lines: type with an input method 100 times and undo | 2133.9 | 1510.8 | 1734.5 | 0.71 | 0.81 |
| 100 lines: edit in 100 places at once | 1011.5 | 963.9 | 922.7 | 0.95 | 0.91 |
| 100 lines: word at a position | 390.5 | 1222.1 | 402.2 | 3.13 | 1.03 |
| 100 lines: find a text, for each line | 97.6 | 309.2 | 110.2 | 3.17 | 1.13 |
| 100 lines: find a text, with the case, for each line | 121.7 | 307.9 | 122.1 | 2.53 | 1.00 |
| 100 lines: find a text that is not there, for each line | 11.2 | 13.5 | 13.7 | 1.21 | 1.22 |
| 100 lines: find a whole word, for each line | 139.2 | 242.1 | 127.0 | 1.74 | 0.91 |
| 100 lines: find `\bvalue\d+\b`, for each line | 101.9 | 414.9 | 145.0 | 4.07 | 1.42 |
| 100 lines: find `compute\(\d+`, for each line | 101.1 | 389.5 | 145.0 | 3.85 | 1.43 |
| 100 lines: find `"[^"]*"`, for each line | 103.4 | 753.9 | 147.7 | 7.29 | 1.43 |
| 100 lines: find `[a-z]+Q`, for each line | 278.4 | 3039.2 | 299.2 | 10.92 | 1.07 |
| 100 lines: find `;\n\s+const`, for each line | 178.0 | 294.1 | 157.1 | 1.65 | 0.88 |
| 100 lines: find the next match | 970.2 | 1043.8 | 730.1 | 1.08 | 0.75 |
| 100 lines: replace all decorations | 208.1 | 285.5 | 247.9 | 1.37 | 1.19 |
| 100 lines: type and replace all decorations | 227.5 | 299.0 | 244.8 | 1.31 | 1.08 |
| 100 lines: decorations of a line | 428.6 | 157.9 | 218.9 | 0.37 | 0.51 |
| 100 lines: type among 1000 decorations and read 50 lines | 9206.8 | 7975.3 | 6390.7 | 0.87 | 0.69 |
| 10000 lines: type 100 characters and undo them | 1207.7 | 757.0 | 908.7 | 0.63 | 0.75 |
| 10000 lines: type 100 characters among Vietnamese and undo | 1253.7 | 761.4 | 903.5 | 0.61 | 0.72 |
| 10000 lines: type 100 Vietnamese characters and undo | 1505.0 | 786.0 | 936.4 | 0.52 | 0.62 |
| 10000 lines: type with an input method 100 times and undo | 2406.9 | 1497.6 | 1796.7 | 0.62 | 0.75 |
| 10000 lines: edit in 100 places at once | 1213.0 | 975.3 | 974.8 | 0.80 | 0.80 |
| 10000 lines: word at a position | 403.4 | 1244.1 | 412.5 | 3.08 | 1.02 |
| 10000 lines: find a text, for each line | 193.9 | 372.0 | 135.3 | 1.92 | 0.70 |
| 10000 lines: find a text, with the case, for each line | 203.5 | 372.1 | 144.5 | 1.83 | 0.71 |
| 10000 lines: find a text that is not there, for each line | 7.9 | 8.0 | 7.5 | 1.01 | 0.95 |
| 10000 lines: find a whole word, for each line | 214.1 | 296.7 | 154.6 | 1.39 | 0.72 |
| 10000 lines: find `\bvalue\d+\b`, for each line | 105.1 | 442.1 | 155.0 | 4.21 | 1.47 |
| 10000 lines: find `compute\(\d+`, for each line | 103.3 | 426.8 | 153.9 | 4.13 | 1.49 |
| 10000 lines: find `"[^"]*"`, for each line | 105.4 | 782.9 | 157.0 | 7.43 | 1.49 |
| 10000 lines: find `[a-z]+Q`, for each line | 277.2 | 3094.2 | 297.7 | 11.16 | 1.07 |
| 10000 lines: find `;\n\s+const`, for each line | 346.1 | 362.7 | 222.4 | 1.05 | 0.64 |
| 10000 lines: find the next match | 1269.5 | 1225.5 | 813.6 | 0.97 | 0.64 |
| 10000 lines: replace all decorations | 295.0 | 357.1 | 335.8 | 1.21 | 1.14 |
| 10000 lines: type and replace all decorations | 309.0 | 370.6 | 346.4 | 1.20 | 1.12 |
| 10000 lines: decorations of a line | 648.7 | 235.0 | 370.1 | 0.36 | 0.57 |
| 10000 lines: type among 1000 decorations and read 50 lines | 16806.6 | 10978.9 | 9068.2 | 0.65 | 0.54 |

### Search in the piece tree

`piece_tree_search`, new code first and then that of `0b2bef0`, load 2.30 before, 3.40 between and 2.66 after, spread up to 11%. "Many pieces" are 1000 edits. A search without regard to case takes as long as one for a text, and for all matches 100 and 100000 lines give the same picture as 10000.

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

`cursor`, load 3.1 at the start, the median of 3 runs. The nanoseconds are for one cursor.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| read 4 options | 1.4 | 2.4 | 1.9 | 1.71 | 1.36 |
| 2000 lines and 1 cursor: right and left | 703.8 | 661.6 | 570.5 | 0.94 | 0.81 |
| 2000 lines and 1 cursor: select right and left | 702.4 | 869.6 | 677.4 | 1.24 | 0.96 |
| 2000 lines and 1 cursor: down and up | 1181.9 | 1331.8 | 1109.5 | 1.13 | 0.94 |
| 2000 lines and 1 cursor: a word right and left | 621.3 | 553.1 | 479.9 | 0.89 | 0.77 |
| 2000 lines and 1000 cursors: right and left | 923.0 | 897.5 | 739.6 | 0.97 | 0.80 |
| 2000 lines and 1000 cursors: select right and left | 913.2 | 1091.7 | 875.6 | 1.20 | 0.96 |
| 2000 lines and 1000 cursors: down and up | 1313.8 | 1396.1 | 1215.4 | 1.06 | 0.93 |
| 2000 lines and 1000 cursors: a word right and left | 752.7 | 783.0 | 667.3 | 1.04 | 0.89 |
| 2000 lines and 1000 cursors: set and merge as many equal ones | 5493.8 | 1933.9 | 2236.2 | 0.35 | 0.41 |
| 2000 lines and 1000 cursors: select columns in as many lines | 881.4 | 1012.1 | 978.6 | 1.15 | 1.11 |
| 100000 lines and 1 cursor: right and left | 732.4 | 662.5 | 596.0 | 0.90 | 0.81 |
| 100000 lines and 1 cursor: select right and left | 718.2 | 870.3 | 727.8 | 1.21 | 1.01 |
| 100000 lines and 1 cursor: down and up | 1211.2 | 1328.7 | 1151.1 | 1.10 | 0.95 |
| 100000 lines and 1 cursor: a word right and left | 633.2 | 550.6 | 509.6 | 0.87 | 0.80 |
| 100000 lines and 1000 cursors: right and left | 914.3 | 907.8 | 758.5 | 0.99 | 0.83 |
| 100000 lines and 1000 cursors: select right and left | 919.6 | 1094.2 | 893.6 | 1.19 | 0.97 |
| 100000 lines and 1000 cursors: down and up | 1370.9 | 1479.7 | 1266.9 | 1.08 | 0.92 |
| 100000 lines and 1000 cursors: a word right and left | 777.3 | 798.0 | 709.1 | 1.03 | 0.91 |
| 100000 lines and 1000 cursors: set and merge as many equal ones | 5591.7 | 1929.5 | 2299.4 | 0.35 | 0.41 |
| 100000 lines and 1000 cursors: select columns in as many lines | 881.0 | 1014.5 | 978.5 | 1.15 | 1.11 |

Before, each key sorted the cursors to merge them, 75 ns for each of 1000. When they are in order and apart that is now seen in one pass, 4 ns. Upstream always sorts.

A cursor without a selection is now converted between the text and the view once, and not three times for its position and the two equal ends of its selection. To move right and left took 1.48 times as long as upstream on the VM and 1.14 on the web before that, and down and up 1.41 and 1.20. The table of the word separators is found at once when it is that of the last time: by words it was 1.61 and 1.59.

### Typing

`typing`, load 5.5 before and 5.4 after, the rows of the long lines in a run of their own with 4.5 and 4.4, after the last change. Spread up to 18% in one row of upstream, 26% in one row ahead of time and 8% on the web. The nanoseconds are for one key and one cursor, with its new text, the new cursor, the tokens of its line, and its part of taking everything back.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: type a letter | 13456.1 | 5507.2 | 7024.7 | 0.41 | 0.52 |
| 100 lines, 1 cursor: type a bracket | 27753.9 | 14323.3 | 24629.9 | 0.52 | 0.89 |
| 100 lines, 1 cursor: Enter and a letter | 61370.2 | 18074.9 | 16316.0 | 0.29 | 0.27 |
| 100000 lines, 1 cursor: type a letter | 14429.1 | 5570.8 | 7163.4 | 0.39 | 0.50 |
| 100000 lines, 1 cursor: type a bracket | 32065.9 | 17361.7 | 31938.3 | 0.54 | 1.00 |
| 100000 lines, 1 cursor: Enter and a letter | 285009.1 | 18541.8 | 15968.0 | 0.07 | 0.06 |
| 100000 lines, 1000 cursors: type a letter | 8866.0 | 4615.7 | 5338.6 | 0.52 | 0.60 |
| 100000 lines, 1000 cursors: type a bracket | 16547.5 | 11493.7 | 14454.7 | 0.69 | 0.87 |
| 100000 lines, 1000 cursors: Enter and a letter | 219195.7 | 14276.5 | 14349.0 | 0.07 | 0.07 |
| lines of 2000 characters, 1 cursor: type a letter | 74615.7 | 71895.2 | 24519.8 | 0.96 | 0.33 |
| lines of 2000 characters, 1 cursor: type a bracket | 147439.5 | 113883.7 | 63250.6 | 0.77 | 0.43 |
| lines of 2000 characters, 1 cursor: Enter and a letter | 87967.6 | 216171.4 | 37130.8 | 2.46 | 0.42 |

With a language that has no rules for the indentation, the part of Enter that looks for an open bracket took 296 µs in a line of 18000 characters, and now takes 8: it looks from the end of the line and not with an expression from its start.

Before, each key made the expression that finds the brackets of the language again, as upstream does. Now each language makes it once. In the run before that, a letter with 1 cursor took 0.60 times as long as upstream ahead of time and 0.76 times on the web.

### Keys through the controller of the cursors

`cursor_controller`, load 3.4 at the end, the median of 3 runs. A row is as in `typing`, with the events, the closing characters that the editor follows and the cursors after undo. A pair is `(` and `)`, of which the second is typed over.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines, 1 cursor: type a letter | 16966.6 | 6691.3 | 9890.4 | 0.39 | 0.58 |
| 100 lines, 1 cursor: type a pair | 28179.1 | 12901.3 | 23948.3 | 0.46 | 0.85 |
| 100 lines, 1 cursor: Enter and a letter | 63082.9 | 17591.8 | 19015.9 | 0.28 | 0.30 |
| 100 lines, 1 cursor: delete a character | 8911.1 | 4297.4 | 8646.7 | 0.48 | 0.97 |
| 100000 lines, 1 cursor: type a letter | 16941.5 | 6773.3 | 9311.3 | 0.40 | 0.55 |
| 100000 lines, 1 cursor: type a pair | 30896.1 | 14614.0 | 27710.5 | 0.47 | 0.90 |
| 100000 lines, 1 cursor: Enter and a letter | 275469.5 | 17750.6 | 19403.4 | 0.06 | 0.07 |
| 100000 lines, 1 cursor: delete a character | 8372.0 | 4280.3 | 8757.8 | 0.51 | 1.05 |
| 100000 lines, 1000 cursors: type a letter | 13409.4 | 6750.8 | 8959.5 | 0.50 | 0.67 |
| 100000 lines, 1000 cursors: type a pair | 14140.8 | 8046.8 | 11340.0 | 0.57 | 0.80 |
| 100000 lines, 1000 cursors: Enter and a letter | 207188.7 | 14789.3 | 17618.0 | 0.07 | 0.09 |
| 100000 lines, 1000 cursors: delete a character | 8683.8 | 4971.8 | 6807.3 | 0.57 | 0.78 |
