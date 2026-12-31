# Dart style

**A port reads like Dart written by hand, not like translated TypeScript.** Use what the language offers, above all its types, wherever it says the same with less code or lets the compiler find a mistake. Agreed with the owner on 2026-12-23.

What must stay is the behavior. Another algorithm or data structure is welcome where it is faster, see [speed.md](speed.md). The order of members and the names, apart from [naming.md](naming.md), stay where nothing speaks against it, so that a reviewer can compare the two.

| Upstream | In Dart |
|---|---|
| Fields assigned in the constructor | A primary constructor: `class const Position(final int lineNumber, final int column)` |
| Static function that creates the class | A named constructor: `new fromPositions(...)`. A factory constructor if it may return an existing object |
| Static function that takes an object of the class | One method on the object, never a static beside it. Only comparison functions passed to `sort` stay static |
| `getX()`, `isX()` without parameters that only read | A getter: `x`, `isX` |
| `equals` of an immutable value | `==` with `hashCode`, and `@immutable` |
| `compare` as the natural order | `Comparable` with `compareTo` |
| Union told apart by a `kind` or `type` field | A `sealed` class with a `switch` that has no default, so that a new case does not compile until it is handled |
| `const enum` | An `enum` with its members and methods. For flags combined with `\|`, an extension type over `int` |
| Number or string with a brand | An extension type |
| Tuple | A record with named fields |
| `interface` | See "Interfaces" in [the port's README](../README.md) |
| `Partial<T>`, options object | Named parameters |
| Chain of `if` on one value, `instanceof` with a cast | A `switch` expression or a pattern |
| Class or namespace with only static functions | Functions of the file, or named constructors of what they create |
| Class or namespace with only constants | Constants of the file, with the prefix `k`. `CharCode` stays a class, because `comma` alone says too little |
| `Emitter` and `Event` | Our own classes with the calls of Dart: `onDidChange.listen(...)`. Not a `Stream`: by default it tells its listeners later, while `Emitter.fire` calls them at once and in order, and the editor relies on that. `MicrotaskEmitter`, `DebounceEmitter` and `PauseableEmitter` wait on purpose; their ports must too |
| Service injected with `@IModelService` | A constructor parameter |
| `throw new Error(...)` | `ArgumentError`, `StateError`, or an error class of its own |
| `Promise`, `undefined` | `Future`, `null`. Where upstream tells `undefined` from `null`, find another way to say it and write it down |
| Name of a type the context already gives | A dot shorthand: `direction == .ltr` |

## Parameters

Agreed with the owner on 2026-12-23, for constructors and functions alike:

- **Named** when there is a `bool`, an optional parameter, or three or more parameters whose order is not obvious: `SingleEditOperation(range: range, text: text)`, `position.copyWith(column: 3)`.
- **Positional** for small values with a familiar order: `Position(line, column)`, `Range(1, 2, 3, 4)`, `Selection`, `Rgba8(r, g, b, a)`. Upstream creates the first three in thousands of places, mostly tests, which stay easy to compare this way.
- The compiler does not notice two swapped numbers. With two positions at hand, write `Range.fromPositions(start, end)`.
- An optional parameter may stay positional where its meaning is obvious, as in `fromPositions(start, [end])` and `delta(lines, columns)`.

## Limits

- **Operators:** `==` for values. Another operator only where the SDK has it for a similar type. `DateTime` has `isBefore`, so `Position` does too.
- **`===` between objects becomes `identical`**, not `==`, unless both sides give the same answer. A `Set` or `Map` keyed by objects becomes `Set.identity()` or `Map.identity()`. This also holds for shared code such as observables. The compiler does not find a mistake here.
- **Hot code** (piece tree, tokens, rendering of a line) keeps typed lists, bit fields and loops where upstream uses them for speed. An extension type costs nothing there; an object or a record for each character does.
- **A constant class sets a field with a conditional value (`a ? b : c`) in `this : ...`**, not at the field: the analyzer of Dart 3.14.3 rejects the latter in constants, although the compilers accept it.
- **Three small constant subclasses that differ in one method can be mixed up by the JIT of Dart 3.14.3,** the compiler of debug builds and of `dart test`. The commands for brackets were a class each, with no fields of their own, and were run through the same call of `EditorCommand.execute`. After some thousand calls the one that goes to a bracket removed the brackets. Compiled ahead of time it was right, and so it was in the JIT with `--no-polymorphic-with-deopt`, `--max-polymorphic-checks=1` or `--inlining-size-threshold=0`. As one class that holds a function the fault did not come back; why is not known. If a test gives another result only after many rounds, try these options first.
- **An abstract method declares no default for an optional parameter.** Dart does not ask for one there and takes that of the implementation, so that a value could only disagree with it. The comment says what counts without a value, and the implementation has a test for it.
- **Comments** name parameters and members in brackets, `[range]`, so that editors link them.

`packages/analysis_options.yaml` has the lints for this. They do not find everything: a class that could have a primary constructor needs a reader.
