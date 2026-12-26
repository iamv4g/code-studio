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

## Options and fonts (`browser/config`)

- **All of it but the width of a text is in `donaco`**: `EditorConfiguration`, `FontMeasurements`, the zoom, the Tab mode and the settings of earlier versions need no page, so they run and are tested without Flutter. `FontMeasurements` gets the function that measures.
- **`EditorEnvironment` is what the view tells**: size, scale of the screen, screen reader, clipboard. Upstream asks the page and watches an element for its size (`elementSizeObserver.ts`), at most once for each frame. In Flutter the layout runs once for each frame and knows the size, so it sets `environment` and nothing is watched. The smallest size of 5 pixels stays.
- **The fonts are not kept for each window.** The scale of the screen is part of a font, so two windows with other scales have two entries.
- **Settings of earlier versions get their new names in `EditorOptions.fromJson`**, so that no caller can forget it. `migrateOptions` gives a new map. Upstream changes the one that it gets, and has three faults here that the port does not have:
  - For `hover: true` and `parameterHints: true` it puts the same object into the settings of every editor. `updateOptions({hover: {enabled: 'off'}})` in one of them then turns the hover off in each editor that gets `hover: true` later.
  - It throws if a new setting has to go into something that is no object, as in `{renderIndentGuides: true, guides: true}`.
  - It throws if an update sets `unicodeHighlight` to null.
- **`tabFocus` and `editorZoom` tell only of a change.** Upstream's `TabFocus` also tells of the same value again, after which nothing changes.
- **`fontFamily` stays a text as in CSS**, as in the settings of VS Code. `BareFontInfo.fontFamilies` has its names for a view, followed by those of the default, as upstream adds them.
- **`fontLigatures` and `fontVariations` have their own types**, since both are texts with some fixed values.
- **A list of `fontLigatures` or `fontVariations` with something wrong in it counts as empty,** as a browser drops such a declaration.
- **`IEditorConfiguration` has what the view model, the layout and the parts of the view need.** The rest of upstream's interface is in `EditorConfiguration`, for the editor and its view, which make it: `rawOptions`, `updateOptions`, `environment`, `isSimpleWidget`, `isDominatedByLongLines`, `reservedHeight` and `glyphMarginDecorationLaneCount`. Upstream's `view.ts` sets the last one through the context of the view.
- **`AccessibilitySupport.of` says what the environment has** when the application has turned the support for screen readers off, although one was found.
- **The menus and the backgrounds of `editorView` are not part of the configuration**, see above.
