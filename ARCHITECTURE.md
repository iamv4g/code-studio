# Architecture

## Layers

```
apps/code_studio   desktop app                       (planned)
packages/fonaco    Flutter view    packages/jonaco   Jaspr view   (planned)
packages/avide_textmate   joins donaco and dextmate, for an app
packages/donaco    pure Dart core    packages/dextmate coloring by TextMate grammars
```

Dependencies point down only. `fonaco` and `jonaco` never depend on each other, and neither do `donaco` and `dextmate`. Only an app uses `avide_textmate`.

**`donaco`** owns everything that does not need a screen: `src/vs/editor/common` and the logic of `src/vs/editor/contrib`. It imports only the SDK libraries and packages allowed in [`tools/lib/purity.dart`](tools/lib/purity.dart). `tools/check_port.dart` enforces this. Its tests run on the VM and compiled to JavaScript, because integers behave differently on the two.

`donaco` has three libraries: `donaco.dart` for applications, `tokenizer.dart` with what one needs besides to write a tokenizer, and `view.dart` with what only the view packages need, which may change without notice.

Pure Dart knows neither the process nor the browser, so `donaco` does not find out on which operating system it runs. The view package sets `operatingSystem` of `base/common/platform.dart` once, before it uses the editor. Without that `donaco` follows the conventions of Linux, and file paths are wrong on Windows. Nothing in `donaco` may keep a value that depends on it from before it is set. Agreed with the owner on 2026-12-23.

For the same reason `setTimeout0` of `platform.dart` and `runWhenGlobalIdle` of `base/common/async.dart` are variables, with a plain `Timer` behind them. On the web the view package has to set `setTimeout0`, because browsers delay nested timers; see [port/notes/view.md](port/notes/view.md). Where it knows of idle time it also sets `runWhenGlobalIdle`.

**`dextmate`** colors code by the TextMate grammars that VS Code has, in pure Dart too. VS Code takes this from two packages outside of `src/vs/editor`, `vscode-textmate` and `vscode-oniguruma`, so that it is no part of the ledger's share of VS Code. An app that does not color does not carry it: `donaco` only knows the interface of a tokenizer. Its regular expressions, in `lib/src/regex`, use nothing of the rest of the package. `tools/check_port.dart` enforces both. See [port/notes/coloring.md](port/notes/coloring.md).

**`avide_textmate`** joins the two for an app that colors its code: it gives `donaco` a tokenizer for each language that has a grammar, and the colors of a theme. The app brings the grammars and the themes, which this repository does not have. It is in pure Dart, uses of both packages only what they export, and neither of them nor a view knows it; `tools/check_port.dart` enforces the first and the last for `donaco` and `dextmate`. Its name is that of the IDE, because the packages of the editor work without it. Agreed with the owner on 2026-12-30.

**`fonaco`** replaces the DOM code of `src/vs/editor/browser` with Flutter render objects. That part is a redesign, not a line-by-line port: upstream's behavior and measurements stay the specification.

**`jonaco`** draws with the DOM, as upstream does, so it can follow `src/vs/editor/browser` closely.

Upstream keeps logic and view code of a contribution together in `contrib/*/browser`. Each of those files is assigned to a package when its port is planned; until then its ledger row says `tbd`.

The commands of the editor belong to `donaco` too, with the form of a command in `editorExtensions.ts` and the logic of `browser/coreCommands.ts`: what a command does is the same in both views, and it needs no screen. The views bind the keys and keep what needs the focus or the DOM. Agreed with the owner on 2026-12-24.

## File layout

A ported file keeps its upstream path below `src/vs`, in snake case:

| Upstream | Here |
|---|---|
| `src/vs/editor/common/core/range.ts` | `packages/donaco/lib/src/editor/common/core/range.dart` |
| `src/vs/editor/test/common/core/range.test.ts` | `packages/donaco/test/editor/test/common/core/range_test.dart` |

## Other directories

- `port/`: the pinned upstream version, the ledger and the notes.
- `parity/`: runs the port and the original TypeScript on the same inputs.
- `tools/`: repository checks, with their own tests.
- `upstream/`: the VS Code checkout. Not committed, never edited.
