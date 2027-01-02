---
name: ts-to-dart
description: Differences between TypeScript and Dart that compile but change behavior. Read before translating upstream code or debugging a port that differs from upstream.
---

# TypeScript to Dart

## Silent differences

| TypeScript | Dart |
|---|---|
| `array.sort()` is stable | `List.sort` is not, nor is `sorted` of `package:collection`. Up to 32 elements it looks so, and a test with few finds nothing: take 40. Use `mergeSort` from `package:collection` when two that compare equal can be told apart |
| `a / b` on integers, then `\| 0` | `a ~/ b` |
| `a % b` keeps the sign of `a` | `%` is never negative. Use `a.remainder(b)` |
| `\| & ^ ~ <<` give signed 32-bit results | 64-bit on the VM, unsigned 32-bit on the web. Finish with `.toSigned(32)`, or `.toUnsigned(32)` for `>>> 0` |
| `-3 >> 1` is `-2` | `-2` on the VM, `4294967294` on the web. Finish with `.toSigned(32)`, or make sure that the value is not negative. Only a run on the web shows it |
| `x \| 0` on an integer | Not a no-op: it wraps to 32 bits, and upstream passes `Number.MAX_SAFE_INTEGER` as a column. Use `x.toSigned(32)` |
| `Math.round(-1.5)` is `-1` | `(-1.5).round()` is `-2`. Use `(x + 0.5).floor()` |
| `s.charCodeAt(i)` out of range is `NaN` | `codeUnitAt` throws |
| `s.substring(a, b)` clamps and swaps | Throws. Clamp first |
| `s.slice(-1)`, `array[-1]`, `array[length]` | Throws. Handle the edge explicitly |
| `value \|\| fallback` replaces `0`, `''` and `false` | `??` replaces only `null` |
| `if (x)` on a number or string | Compare with `0` or `isNotEmpty` |
| `undefined` and `null` differ | Only `null`. Check whether upstream tells them apart |
| `===` on objects is identity | `identical(a, b)`. Values such as `Position` and `Range` override `==`; so `Set` and `Map` keyed by them need `.identity()` |
| `1.0.toString()` | `1.0` on the VM, `1` on the web |
| Code at the top of a module runs when it is imported: `export const x = register(...)` | Nothing runs on import, and a top-level variable is created when it is first read. What registers itself upstream is left out without an error. Put constants into a list that the registry starts with |

## Same in both

Strings are UTF-16 with the same offsets. `RegExp` has JavaScript syntax. `Map` and `Set` keep insertion order.

`RegExp` has no `lastIndex`: use `allMatches(s, start)` for the `g` flag and `matchAsPrefix(s, start)` for the `y` flag.

## Language limits

- A Dart class cannot have a static and an instance member with one name; upstream does this often (`Range.isEmpty`); only the method of the object remains. Reserved words such as `with` cannot name a method. See `port/notes/naming.md`.
- Dart accepts a value as an interface only if its class declares it. What an upstream `interface` becomes is decided in `port/ledger/interfaces.tsv`; see `port/README.md`.
