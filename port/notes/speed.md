# Speed

The aim: no operation more than 5% slower than upstream, compiled ahead of time and on the web, compared with upstream in Node. It is an aim and no gate. What stays behind has its reason here.

## How to measure

`dart run parity/bin/benchmark.dart NAME [RUNS [ONLY]]` runs the same work in upstream, in the port compiled ahead of time and in the port on the web, in turn, and gives the median of the runs, the smallest and the largest. The rows `check` have to be equal on all sides. The programs are in `parity/benchmark`.

- Measure on a quiet machine. Other work shifts the sides differently.
- Measure small and large inputs. A gain at 100 can hide a cost that grows with the square.
- **A substring of V8 is a view of the text and copies nothing;** the VM copies it. A row that only asks for the length of a line counts the copy on one side alone. The rows that read the characters are the fair ones.
- **On the web, ask for the profile without minified names:** `dart compile js -O4 --no-minify`, then `node --cpu-prof`.
- **Prepare numbers before the clock starts.** `%` on numbers above 2^31 took 30% of one row on the web.

## What is known of the platforms

Dart 3.14.3 and Node 26.5 on an Apple M1 Pro.

- **`String.fromCharCodes` of a part of a `Uint16List` is slow on the web:** 1145 ns for 25 characters, against 5 ns for a substring. The SDK goes through `skip` and `take` and checks each character. Only `Uint8List` and plain lists have a short way. On the VM it takes 123 ns, a substring 14 ns.
- **`+` of two strings is a call into the runtime on the VM,** 50 to 70 ns. `StringBuffer.write` takes 14 ns, but `toString` copies.
- **A line in several pieces is joined by copying on the VM.** V8 only links the parts. `List.join` is about 20% faster than `StringBuffer` there and nearly twice as slow on the web, so that the port keeps `StringBuffer`.

## Behind upstream for a reason

- **Lines with many pieces, ahead of time:** 1.5 times for reading the characters of a line that was edited about 20 times, 1.6 times for finding and joining a line in 3 pieces. This is the copy above. A line that nobody edited is read faster than upstream.
- **Regular expressions of the VM** are 5 to 16 times slower than those of V8. This is seen in "read the tokens" of the brackets.

## Measurements

2026-12-24, Apple M1 Pro with 8 cores and 32 GB, macOS, 3 runs in turn. The load is the average of one minute. Nanoseconds for each operation; the last two columns are the port divided by upstream. The text buffer was measured on `c134a52` before and after the change, all else on `42c5bc8`.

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

`text_buffer`, load 3.15 before and 2.66 after, spread up to 9%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| type 100000 characters and read | 2992.2 | 502.5 | 433.4 | 0.17 | 0.14 |
| 100 lines: open, for each line | 92.0 | 86.2 | 95.2 | 0.94 | 1.03 |
| 100 lines: type in one place | 275.0 | 318.7 | 307.7 | 1.16 | 1.12 |
| 100 lines: type and read the line | 605.0 | 635.5 | 714.7 | 1.05 | 1.18 |
| 100 lines: edit in scattered places | 621.3 | 709.7 | 651.5 | 1.14 | 1.05 |
| 100 lines: read all lines | 79.4 | 306.6 | 135.3 | 3.86 | 1.70 |
| 100 lines: read all characters | 231.6 | 354.2 | 274.8 | 1.53 | 1.19 |
| 100 lines: read scattered lines | 111.0 | 310.8 | 142.5 | 2.80 | 1.28 |
| 100 lines: read the edited lines | 115.1 | 318.6 | 148.4 | 2.77 | 1.29 |
| 100 lines: read scattered characters | 250.8 | 349.3 | 273.1 | 1.39 | 1.09 |
| 100 lines: offset to position and back | 92.5 | 98.5 | 85.8 | 1.06 | 0.93 |
| 100000 lines: open, for each line | 119.5 | 90.4 | 126.9 | 0.76 | 1.06 |
| 100000 lines: type in one place | 323.6 | 363.0 | 344.1 | 1.12 | 1.06 |
| 100000 lines: type and read the line | 696.7 | 733.8 | 788.7 | 1.05 | 1.13 |
| 100000 lines: edit in scattered places | 912.0 | 852.0 | 841.9 | 0.93 | 0.92 |
| 100000 lines: read all lines | 32.4 | 52.3 | 36.6 | 1.61 | 1.13 |
| 100000 lines: read all characters | 119.0 | 92.7 | 121.9 | 0.78 | 1.02 |
| 100000 lines: read scattered lines | 186.4 | 123.1 | 97.7 | 0.66 | 0.52 |
| 100000 lines: read the edited lines | 182.4 | 294.9 | 143.0 | 1.62 | 0.78 |
| 100000 lines: read scattered characters | 276.3 | 163.2 | 187.0 | 0.59 | 0.68 |
| 100000 lines: offset to position and back | 256.4 | 169.7 | 165.5 | 0.66 | 0.65 |

### Disposables and events

`disposables`, load 2.55 before and 2.87 after, spread up to 8%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| store with 2: add all and dispose | 35.0 | 273.6 | 210.6 | 7.82 | 6.02 |
| store with 2: delete one and add it | 26.5 | 77.1 | 215.4 | 2.91 | 8.13 |
| store with 100: add all and dispose | 26.8 | 129.9 | 161.7 | 4.85 | 6.03 |
| store with 100: delete one and add it | 38.0 | 84.5 | 252.3 | 2.22 | 6.64 |
| store with 10000: add all and dispose | 39.5 | 149.5 | 164.6 | 3.78 | 4.17 |
| store with 10000: delete one and add it | 71.5 | 99.5 | 405.5 | 1.39 | 5.67 |
| emitter with 1: listen and dispose | 87.0 | 218.3 | 330.1 | 2.51 | 3.79 |
| emitter with 1: fire, for each listener | 6.2 | 11.6 | 6.5 | 1.87 | 1.05 |
| emitter with 3: listen and dispose | 84.7 | 155.1 | 251.4 | 1.83 | 2.97 |
| emitter with 3: fire, for each listener | 7.9 | 17.4 | 6.4 | 2.20 | 0.81 |
| emitter with 1000: listen and dispose | 114.4 | 237.0 | 444.7 | 2.07 | 3.89 |
| emitter with 1000: fire, for each listener | 6.4 | 15.4 | 6.5 | 2.41 | 1.02 |

### Undo

`undo`, load 2.87 before and 3.82 after, spread up to 4%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 10 elements: push | 40.5 | 201.1 | 186.0 | 4.97 | 4.59 |
| 10 elements: undo all and redo all | 71.3 | 110.1 | 90.6 | 1.54 | 1.27 |
| 10 elements: get the last one | 10.1 | 21.1 | 9.7 | 2.09 | 0.96 |
| 1000 elements: push | 35.9 | 184.9 | 176.3 | 5.15 | 4.91 |
| 1000 elements: undo all and redo all | 70.6 | 96.5 | 86.0 | 1.37 | 1.22 |
| 1000 elements: get the last one | 10.7 | 21.2 | 9.7 | 1.98 | 0.91 |
| type 10 characters into one change | 58.9 | 255.3 | 161.2 | 4.33 | 2.74 |
| type 1000 characters into one change | 63.9 | 301.6 | 167.6 | 4.72 | 2.62 |
| join 1000 changes with 1000 others | 39.8 | 185.1 | 106.1 | 4.65 | 2.67 |
| write 1000 changes and read them | 236.6 | 120.0 | 564.4 | 0.51 | 2.39 |

### Observables

`observables`, load 3.82 before and 3.08 after, spread up to 7%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| deriveds of one source | 251.3 | 254.4 | 218.3 | 1.01 | 0.87 |
| chain of deriveds | 176.1 | 211.4 | 225.5 | 1.20 | 1.28 |
| sources in a transaction | 127.9 | 107.6 | 86.1 | 0.84 | 0.67 |
| autoruns of one source | 152.2 | 105.8 | 110.4 | 0.70 | 0.73 |
| deriveds observed and left | 257.5 | 264.8 | 280.1 | 1.03 | 1.09 |
| reads of a known value | 8.3 | 4.1 | 5.0 | 0.49 | 0.60 |

### Tokens

`tokens`, load 3.08 before and 2.88 after, spread up to 6%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: set the tokens | 65.0 | 34.3 | 49.1 | 0.53 | 0.76 |
| 100 lines: get the tokens and read them | 56.4 | 48.6 | 51.5 | 0.86 | 0.91 |
| 100 lines: find the token of each character | 9.1 | 6.1 | 6.6 | 0.67 | 0.73 |
| 100 lines: type and delete a character | 37.0 | 59.1 | 22.3 | 1.60 | 0.60 |
| 100 lines: break and join a line | 142.3 | 168.9 | 119.0 | 1.19 | 0.84 |
| 100 lines: write the tokens and read them | 71.7 | 74.2 | 124.9 | 1.03 | 1.74 |
| 100 lines: add the semantic tokens | 222.6 | 321.2 | 198.1 | 1.44 | 0.89 |
| 100 lines: type among semantic tokens | 4.8 | 4.7 | 5.7 | 0.98 | 1.19 |
| 10000 lines: set the tokens | 75.3 | 34.7 | 51.6 | 0.46 | 0.69 |
| 10000 lines: get the tokens and read them | 50.9 | 48.4 | 51.5 | 0.95 | 1.01 |
| 10000 lines: find the token of each character | 10.4 | 6.0 | 6.6 | 0.58 | 0.63 |
| 10000 lines: type and delete a character | 41.9 | 58.3 | 22.4 | 1.39 | 0.53 |
| 10000 lines: break and join a line | 4793.4 | 13677.3 | 6354.6 | 2.85 | 1.33 |
| 10000 lines: write the tokens and read them | 72.2 | 91.9 | 120.7 | 1.27 | 1.67 |
| 10000 lines: add the semantic tokens | 273.1 | 343.0 | 212.4 | 1.26 | 0.78 |
| 10000 lines: type among semantic tokens | 4.5 | 4.2 | 5.2 | 0.93 | 1.16 |

### Brackets

`bracket_pairs`, load 2.88 before and 2.50 after, spread up to 14%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 lines: read the tokens | 75.9 | 205.4 | 93.4 | 2.71 | 1.23 |
| 100 lines: parse tokens | 22.3 | 40.5 | 36.2 | 1.82 | 1.62 |
| 100 lines: parse after typing | 3462.3 | 5117.5 | 4320.0 | 1.48 | 1.25 |
| 10000 lines: read the tokens | 77.5 | 205.1 | 91.9 | 2.65 | 1.19 |
| 10000 lines: parse tokens | 29.3 | 41.5 | 43.3 | 1.42 | 1.48 |
| 10000 lines: parse after typing | 6133.7 | 8079.4 | 8449.2 | 1.32 | 1.38 |

### Decorations

`interval_tree`, load 2.50 before and 2.23 after, spread up to 4%.

| | Upstream | AOT | Web | AOT | Web |
|---|---:|---:|---:|---:|---:|
| 100 decorations: insert, resolve and delete | 53.1 | 92.0 | 93.9 | 1.73 | 1.77 |
| 100 decorations: type and delete a character | 223.1 | 262.6 | 290.4 | 1.18 | 1.30 |
| 100 decorations: search 1000 characters | 429.5 | 677.1 | 574.5 | 1.58 | 1.34 |
| 100 decorations: get all | 9.3 | 15.1 | 13.2 | 1.62 | 1.42 |
| 30000 decorations: insert, resolve and delete | 220.4 | 302.4 | 416.7 | 1.37 | 1.89 |
| 30000 decorations: type and delete a character | 404.1 | 444.7 | 463.6 | 1.10 | 1.15 |
| 30000 decorations: search 1000 characters | 853.5 | 984.5 | 882.5 | 1.15 | 1.03 |
| 30000 decorations: get all | 10.9 | 18.7 | 17.5 | 1.72 | 1.61 |
