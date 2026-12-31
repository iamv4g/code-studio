# The Dart VM

## A call can run the method of another class

Found on 2026-12-31 with Dart 3.14.3, there from 3.0.0 to the newest one tried, 3.15.0-253.0.dev. A call of an overridden method can run the override of a sibling class. It then reads the fields of an object of a class that it does not know.

It takes all of these:

- The call is on `this`, written out or not, and is one of a method or an operator. Setters are not concerned.
- It passes an argument whose type is a type parameter of the class, or has one in it, and the override names another type, such as `int` for `T`. A parameter that is only `covariant` is not concerned.
- Two classes or more share that override, and their numbers in the VM are not neighbors. A class between them is enough.
- The compiler writes the shared method into the caller, and in it a further call on the object.

The compiler writes the method out once for all classes that share it and has to forget which class it was first written for. It forgets the type of the argument instead (`CheckInlinedDuplicate` in `runtime/vm/compiler/backend/inliner.cc`), and calls the methods of the first class for all.

What it did here, before the repair:

| | While the program runs (JIT) | Ahead of time |
|---|---|---|
| Commands, by `executeJson` | 29 of 342 groups of three classes ran a wrong one, such as a movement of the cursor for Delete; some crashed | right, and no such place in the whole example app for arm64 and x64 |
| Layers of widgets in the view | not tried; the classes that share a method are neighbors, so it needs a class between them first | no such place either |

So builds for release were right, but debug builds and tests were not. That releases were right came from the shape of the program, not from a rule: a small program with the same form is wrong there from the first call.

The three commands for brackets were the first case. They are one class with a function since then, which would no longer be needed.

**The rule:** a base with type parameters does not call such a method on `this`, but through a getter that returns `this`:

```dart
EditorCommand<T> get _self => this;
```

The VM marks a call as one on `this` only if the source has `this` there, and only then gives the argument the type that is in the way. So this does not depend on what the compiler writes into what.

`dart run tools/check_shared_overrides.dart`, part of the static checks, finds a call that breaks the rule, also in the Dart and Flutter libraries when our classes inherit from them. It reports it as soon as two classes share the override. It does not see classes of an application that uses the packages, calls by `dynamic`, and libraries that none of our classes inherits from. `commands_in_turns_test.dart` runs commands of the two kinds in turns and fails without the getter.
