# Example of fonaco

One window with the editor, to try it by hand: a small file, one with a million lines and one with very long lines; one or two editors with the same text; light and dark; the size of the font; lines wrapped or not; an Edit menu on macOS, which is also for the text field.

```sh
cd packages/fonaco/example
flutter run -d macos --profile
```

`lib/main.dart` uses only what `donaco.dart` and `fonaco.dart` export, as any application would. The text has one color: a theme for the tokens of a language is not ported yet.
