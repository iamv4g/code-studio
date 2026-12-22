# code-studio

A port of the VS Code editor (Monaco) from TypeScript to Dart, and a native code editor built on it with Flutter. No WebView, no JavaScript engine in the editor.

**Status: the repository is set up, nothing is ported yet.** The target is VS Code 1.151.0, on macOS first.

| Package | What it is | State |
|---|---|---|
| [`donaco`](packages/donaco) | The editor core in pure Dart: text model, cursors, view model, logic of editor features | Empty |
| `fonaco` | The Flutter view: painting, text input, mouse, scrolling | Planned |
| `jonaco` | The [Jaspr](https://jaspr.site) view, drawing with the DOM | Planned, after `fonaco` |
| `code_studio` | The desktop app | Planned |

## Proof, not claims

Upstream is the specification. The [ledger](port/README.md) has one row per upstream source file, and a row is `verified` only when the upstream tests that cover it are ported and pass. CI compares the test names with upstream's and runs `donaco` on the Dart VM and on Chrome.

## Development

You need Flutter 3.50.3 (which includes Dart 3.14.3), Git and Chrome.

```sh
flutter pub get
git config core.hooksPath .githooks
dart run tools/fetch_upstream.dart   # VS Code sources, for reference
dart run tools/check.dart            # everything CI checks
```

[AGENTS.md](AGENTS.md) has the working rules and [ARCHITECTURE.md](ARCHITECTURE.md) the structure.

## Credits

The port is derived from [Visual Studio Code](https://github.com/microsoft/vscode), copyright Microsoft Corporation, under the MIT License. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The process is inspired by [RSCode](https://github.com/rokartur/rscode). This project is not affiliated with Microsoft.
