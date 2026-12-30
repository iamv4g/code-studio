# Example of fonaco

One window with the editor, to try it by hand: a small file, one with a million lines and one with very long lines; one or two editors with the same text; light and dark; the size of the font; lines wrapped or not; an Edit menu on macOS, which is also for the text field.

```sh
cd packages/fonaco/example
flutter run -d macos --profile
```

The code is colored by `avide_textmate`, with grammars and colors that `lib/coloring.dart` has for this example alone: a little of Dart, and SQL inside of it. The two large files are plain text. In a language they would have no colors either, because one has too many lines for it and the other too long ones, as in VS Code.

The example uses only what its packages export, as any application would.
