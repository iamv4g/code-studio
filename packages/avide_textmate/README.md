# avide_textmate

Colors the code in an editor of `donaco` by TextMate grammars, with the same tokens as VS Code. It joins `donaco`, the editor, and `dextmate`, which reads the grammars. Neither of them knows it, so that an app without colors carries nothing of it.

The app brings the grammars and the themes. This package has none, because each has a license of its own.

```dart
final coloring = TextMateColoring(
  languages: services.languages, // of the EditorServices
  readGrammar: (scopeName) async => switch (files[scopeName]) {
    final file? => await rootBundle.loadString(file),
    null => null,
  },
  theme: TextMateTheme(
    [darkVs, darkPlus], // the parsed files, those that are included first
    foreground: .fromHex('#D4D4D4'),
    background: .fromHex('#1E1E1E'),
  ),
);

services.languages.registerLanguage(
  const LanguageExtensionPoint(id: 'html', extensions: ['.html']),
);
coloring.add(
  const TextMateLanguage(
    'html',
    scopeName: 'text.html.basic',
    embeddedLanguages: {'source.js': 'javascript'},
  ),
);

coloring.theme = light; // all texts get their colors anew
coloring.dispose(); // and lose them
```

- A grammar is read when the first text in its language is opened. A language can also be added later: the texts that are open then get their colors.
- With `readPackedGrammar` the first lines have their colors sooner. It gives the bytes that `packGrammar` made of a grammar, see the README of [dextmate](../dextmate/README.md). Without a pack that can be used the grammar is read as before.
- An app has one `TextMateColoring`, because the tokenizers and the colors belong to all editors, as in VS Code.
- What is different from VS Code is in [port/notes/coloring.md](../../port/notes/coloring.md).
