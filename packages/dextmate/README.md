# dextmate

The coloring of code by TextMate grammars, as VS Code does it, in pure Dart: the same grammar gives the same tokens. It plugs into `donaco`, which works without it, so that an app that does not color does not carry it.

So far it has the regular expressions in the syntax of Oniguruma, which the grammars are written in, the scanner that finds which of many matches first in a line, the rules that a grammar has, the scopes that they give to a line, the registry that loads grammars, and the themes. See [port/notes/coloring.md](../../port/notes/coloring.md) for what they do in another way.

## Packed grammars

Until the first lines have their colors, most of the time goes into the JSON of a grammar and into its expressions. `packGrammar` does that work once and gives bytes, for `readPacked` of `GrammarRegistry` or `readPackedGrammar` of `TextMateColoring`. The JSON stays the source: a pack that is broken or comes from another version of this package is noticed when the grammar is loaded, and the JSON is read.

- **The grammars of an app** are packed when it is built: `dart run dextmate --input=FILE --output=FILE`. In a Flutter app that is the transformer of an asset, which then has the pack in place of the JSON:

  ```yaml
  dev_dependencies:
    dextmate: ...
  flutter:
    assets:
      - path: assets/packed/toml.tmLanguage.json
        transformers:
          - package: dextmate
  ```

- **A grammar that a user adds** is packed once, for example with `Isolate.run(() => packGrammar(text))`, because it can take 100 ms and more. The app keeps the bytes beside something that says from which text they are, such as the version of the extension.
- **Never take a pack from someone else.** Its programs run without a check. Take the JSON and pack it.
- A pack is larger than the JSON, above all when both are compressed. Over a network, load the JSON.
