# code-studio

A port of the VS Code editor (Monaco) from TypeScript to Dart, and a native code editor built on it with Flutter. No WebView, no JavaScript engine in the editor.

**Status: the port has just started; there is no usable editor yet.** See the [progress](port/STATUS.md). The target is VS Code 1.151.0, on macOS first.

| Package | What it is | State |
|---|---|---|
| [`donaco`](packages/donaco) | The editor core in pure Dart: text model, cursors, view model, logic of editor features | Started |
| [`fonaco`](packages/fonaco) | The Flutter view: painting, text input, mouse, scrolling | Started, no view yet |
| [`dextmate`](packages/dextmate) | Coloring by TextMate grammars in pure Dart: the scopes of a line and what a theme makes of them | Complete, without a cache |
| [`avide_textmate`](packages/avide_textmate) | Joins the two: colors the texts of `donaco` by the grammars and themes that an app brings | Colors texts by grammars and themes, with languages within others. The fonts that a theme gives to tokens are not shown yet ([#333](https://github.com/iamv4g/code-studio/issues/333)) |
| [`jonaco`](packages/jonaco) | The [Jaspr](https://jaspr.site) view, drawing with the DOM | Placeholder, after `fonaco` |
| `code_studio` | The desktop app | Planned |

## Proof, not claims

Upstream is the specification. The [ledger](port/README.md) has one row per upstream source file, and a row is `verified` only when the upstream tests that cover it are ported and pass. CI compares the test names with upstream's, runs `donaco` on the Dart VM and on Chrome, compares its results with the original TypeScript on generated inputs, and puts small faults into changed functions to see that the checks notice. See the [gates](port/README.md#gates).

## Development

You need Flutter 3.50.3 (which includes Dart 3.14.3), Git and Chrome.

```sh
flutter pub get
git config core.hooksPath .githooks
dart run tools/fetch_upstream.dart   # VS Code sources, for reference
dart run tools/check.dart            # everything CI checks
```

[AGENTS.md](AGENTS.md) has the working rules and [ARCHITECTURE.md](ARCHITECTURE.md) the structure.

## License

[Apache-2.0](LICENSE). The port is derived from [Visual Studio Code](https://github.com/microsoft/vscode) by Microsoft, whose MIT notice is kept in [NOTICE](NOTICE). The process is inspired by [RSCode](https://github.com/rokartur/rscode).

Not affiliated with Microsoft. Visual Studio Code is a trademark of Microsoft.
