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
- **Settings of earlier versions get their new names in `EditorOptions.fromJson`**, so that no caller can forget it. `migrateOptions` gives a new map. Upstream changes the one that it gets, and has three faults here that the port does not have. Each was run with upstream's own functions, not in the window of VS Code. All three need a setting that is out of date or wrong; with the settings that VS Code has today both do the same, so nobody loses anything.
  - **`hover: true` and `parameterHints: true`**, the old form of `hover.enabled` and `parameterHints.enabled`. Upstream puts the same object into the settings of every editor. When one of them is changed later to `{hover: {enabled: 'off'}}`, each editor that is opened after it with `hover: true` shows no hover, although its settings ask for it, until the program starts again. In the port it shows the hover.
  - **`guides: true` together with the old `renderIndentGuides`.** `guides` is a group of settings, and `true` is no value for it. Upstream throws "Cannot create property 'indentation' on boolean 'true'" when it makes the editor or changes its settings, so that the editor does not open or keeps its old settings. The port takes the group as empty and uses `renderIndentGuides`.
  - **`unicodeHighlight: null` in a change of the settings.** Upstream throws "Cannot read properties of null", and the change is lost, also that of the other settings in it. The port takes null for the default, as upstream itself does when the editor is made with it.
- **Fonts can come late.** `SystemFontMeasurements` of `fonaco` measures again when Flutter says that it has got other fonts: those that the application loads, and on Windows those that the user installs. Upstream leaves that to the application, which has to call `remeasureFonts`.
- **`tabFocus` and `editorZoom` tell only of a change.** Upstream's `TabFocus` also tells of the same value again, after which nothing changes.
- **`fontFamily` stays a text as in CSS**, as in the settings of VS Code. `BareFontInfo.fontFamilies` has its names for a view, followed by those of the default, as upstream adds them.
- **`fontLigatures` and `fontVariations` have their own types**, since both are texts with some fixed values.
- **A list of `fontLigatures` or `fontVariations` with something wrong in it counts as empty,** as a browser drops such a declaration.
- **A font that looks too small is measured three times, and not for ever.** Upstream doubts a font with a width of 2 pixels or less, uses 5 pixels in its place and measures it again every 5 seconds, as long as the editor is open. That helps when a font was not loaded yet. A font that really is so narrow would keep a timer running and never get its own widths. Here a third reading that says the same is believed, so that nothing runs at rest and the text has its real width. Only a width of 0 is asked for again and again, as in upstream.
- **`IEditorConfiguration` has what the view model, the layout and the parts of the view need.** The rest of upstream's interface is in `EditorConfiguration`, for the editor and its view, which make it: `rawOptions`, `updateOptions`, `environment`, `isSimpleWidget`, `isDominatedByLongLines`, `reservedHeight` and `glyphMarginDecorationLaneCount`. Upstream's `view.ts` sets the last one through the context of the view.
- **`AccessibilitySupport.of` says what the environment has** when the application has turned the support for screen readers off, although one was found.
- **The menus and the backgrounds of `editorView` are not part of the configuration**, see above.

## A frame (`view.ts`)

- **The parts are prepared while Flutter lays out,** once for each picture, and painted after that. Upstream asks the browser for a frame of its own. So a new size, a step of a smooth scroll and a scroll to the cursor are in the next picture, and not in the one after it.
- **When the lines scroll while they are prepared, the parts are prepared again in the same frame,** up to three times. That happens when the cursor has to be seen and it was not known how wide its line is. Upstream shows the old place for one picture.
- **Layers that change alone are painted alone:** the text with its background, and the scrollbars with the shadow. On macOS the engine draws the whole window again for each picture, also where nothing has changed, but it need not record what has not changed.
- **Nothing runs at rest.** No timer and no frame is asked for when nothing changes, nor by an event that concerns no part. The scrollbars stop asking when they have faded. An editor that is not on the screen lets go of the mouse and moves no more by itself: one that is out of the tree, in a hidden tab (`Visibility`, `IndexedStack`) or on a page below another one. Only a smooth scroll that has begun goes to its end.
- **The configuration tells of a new size while Flutter lays out,** so that the first picture has it. Who listens to `onDidChange` must not rebuild a widget at once.
- **There is no `EditorRenderingCoordinator`.** It lets all editors read from the page before one of them writes to it. There is no page here.

## Scrolling (`base/browser/ui/scrollbar`)

- **The logic is in `donaco`:** the size and place of the slider, when a scrollbar is seen, what a turn of the wheel does. It needs no screen. `fonaco` has what draws and hears the mouse.
- **A trackpad counts as in VS Code:** Chromium takes 40 pixels of macOS for a notch and the editor scrolls 50 for a notch, so that the text moves by 1.25 times the way that the system says.
- **After the fingers have left, the text goes on by our own computation.** macOS and Windows do that for each program, and VS Code gets it from Chromium; Flutter's engine drops what they send then. On Linux the system does not do it, so there it depends on the option `inertialScroll`, which is off as in upstream. Not checked: whether Chromium does it by itself on Wayland. `WheelScroller` uses the numbers of Flutter's own lists on macOS. Nobody has compared how that feels with VS Code yet. It stops at the end of the text and when something else scrolls.
- **A notch of the wheel on Windows** is 100 pixels of the screen for Flutter's engine, whatever the scale of the screen is, if the system is set to scroll three lines for a notch. With another number of lines the text scrolls by as much more or less. In VS Code it does not, and Flutter does not say the number. If the system is set to scroll by a whole screen, the engine's number means nothing.
- **One decision for each movement of two fingers:** whether it scrolls the editor or what is around it is decided when it begins.
- **A turn of the wheel that scrolls smoothly leaves a smooth scroll in the other direction alone.** Upstream fills in the present place for the direction that did not turn, so that a turn downwards ends a smooth scroll to the side where it is.
- **Without room for its slider a scrollbar cannot be dragged.** Upstream divides by zero there or scrolls the wrong way.
- **The arrows at the ends of a scrollbar are not ported.** The settings of VS Code do not have them; an application can ask for them, and they need the icons.
- **A line whose surrounding begins exactly one pixel above the text is revealed too.** Upstream takes -1 for "do not scroll", so that it does nothing there. The smallest case: 21 empty lines of 20 pixels, an editor 82 pixels high, `setScrollTop(5)` and then `revealPosition` of line 3. Upstream stays at 5. With a height of 84 it scrolls to 0, as the port does for both. That is seen only as a line above that is cut off.
- **The shadow below the upper edge is a gradient,** where upstream has a `box-shadow` of the same color and height.

## `package:donaco/view.dart`

It has what only a view of the editor needs of the core. It is for `fonaco` and `jonaco`, and may change without notice; `donaco.dart` is for applications. Nothing is exported by both.
