# View

What `fonaco` takes from `src/vs/editor/browser`, and in which order. Agreed with the owner on 2026-12-23. `port/stages.json` has the paths.

- **Stage 6 is what a person needs to type in an editor**: lines, scrolling, caret, selection, mouse, keyboard, line numbers and the basic commands. It also needs a simple copy and paste, although `clipboardUtils.ts` with its rich formats belongs to stage 6b.
- **Stage 6b completes the editor**: the other view parts, the services for features and the support for screen readers.
- **The diff editors and the minimap are part of stage 7.**
- **The GPU renderers are skipped** (`viewLinesGpu`, `editorViewGpu`, `rulersGpu`, `gpuMark`). Upstream uses them only with `editor.experimentalGpuAcceleration`, which is `off` by default, and Flutter draws on the GPU by itself. `RenderingContext` merges the ranges of `ViewLinesGpu` with those of `ViewLines`; here there is only one source.
- **Text input through a hidden `textarea` is skipped**, because Flutter gets text from the system. `jonaco` may need it. Two names of the skipped files are used by files that stay: `IVisibleRangeProvider` in `nativeEditContext.ts`, and `TextAreaSyntethicEvents.Tap` in `pointerHandler.ts`.
- **The upstream tests of skipped files still count in `STATUS.md`.** Decide for each file when its area is ported: `textAreaInput.test.ts` has recorded sequences of input methods that are useful for Flutter too.
- **A view that builds HTML text encodes `linesDecorationsTooltip` itself**, as an attribute. The model keeps the text as it was given, while `linesDecorations.ts` relies on the constructor of `ModelDecorationOptions`, which encodes it upstream. A tooltip may hold text of a file, and a quotation mark in it must not end the attribute. A view that sets the property of an element, or draws the tooltip, does not encode it.
- **On the web the view package has to set `setTimeout0`** of `base/common/platform.dart`, before it uses the editor, for example with a message to a `MessageChannel`. Browsers delay nested timers, so that without it the background tokenizer of the port takes 945 to 1052 ms for 100000 lines in Chrome, and with a message 161 to 168 ms. See "Open" in [speed.md](speed.md). `runWhenGlobalIdle` of `base/common/async.dart` is a variable too, for a view that knows when it is idle.

## The package `fonaco`

- **`initializePlatform()` tells `donaco` what it cannot find out,** and an application calls it once, before it uses the editor. An iPad counts as a Mac and Android as Linux, as in upstream, which asks the browser. In a browser it also sets `setTimeout0` to a message to a `MessageChannel`. The function runs in the zone of its caller, as that of a `Timer`, so that `runZonedGuarded` gets its errors. `runWhenGlobalIdle` keeps the default of `donaco` until there are frames to measure.
- **`testWidgets` does not control this message:** in Chrome `tester.pump` does not bring the function, on the VM it does. Tests keep the `setTimeout0` of `donaco` unless they test the other one, and set it back.
- **The tests measure with JetBrains Mono 2.304** in `test/fonts`, so that each machine gets the same widths. It is not part of the package. Its characters are 600/1000 em wide, apart from combining marks, and it has ligatures and the letters of Vietnamese, but no Chinese: a test must not depend on the width of a character that it lacks.
- **`package:test` has to fit the version of `test_api` that the Flutter SDK pins,** because one workspace has one version of each package. With Flutter 3.50.3 that is `test` 1.32.0. A newer Flutter allows a newer one.
