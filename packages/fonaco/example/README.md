# Example of fonaco

One window with the editor, to try it by hand: a small file, one with a million lines and one with very long lines; one or two editors with the same text; light and dark; the size of the font; lines wrapped or not; an Edit menu on macOS, which is also for the text field.

```sh
cd packages/fonaco/example
flutter run -d macos --profile
```

The code is colored by `avide_textmate`, with grammars and colors that `lib/coloring.dart` has for this example alone: a little of Dart, and SQL inside of it. The lines of the long file are too long to be colored, as in VS Code.

The example uses only what its packages export, as any application would.
