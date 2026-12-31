# The atlas of glyphs

Plain text of an editor is drawn from images that hold its letters, in place of one paragraph of the engine for each line. VS Code has something like it in `browser/gpu`, which is off by default there and drawn with WebGPU. This one is our own, no port of that. The owner agreed to it on 2026-12-29, with what is worse than before, see below. The reason is under "A letter on Windows" in [speed.md](speed.md): the engine needs a draw command for each run of one color, and most of the time of a picture goes into them. From an image a whole page takes a few.

## Form

- **It is a cache beside the paragraphs.** What is not in it is drawn as a paragraph, with the same pixels, so nothing waits for it and nothing is lost without it. `LineText` decides that for each piece of a line.
- **`GlyphAtlas`** has the letters of one font, of its `FontInfo` with the size and the pixels for each point. All editors with this font share one. It is counted who uses it, and with the last one its images go. So a step of the zoom, another theme of fonts and a window on another screen begin with a new one, and nothing stays of the old one.
- **The key of a letter is its look with the color, its character, and its place in quarters of a pixel.** The color belongs to it, because Impeller makes light letters thicker than dark ones: white letters that are tinted look wrong.
- **`GlyphSheet`** is one image with letters, made by a `GlyphPrinter`. When a picture has missed letters, a sheet with up to 128 of them is made after the frame, with fewer if they are large. Many small sheets are joined to one. All sheets of a font take at most 4 MB. Above that, those go that were not needed for the longest time, but none that was needed within the last second. Without that second a text that needs more than fits, large letters in many colors, made and dropped images with nearly every picture while it scrolled. Now it is drawn in part from the atlas and the rest as before.
- **`GlyphPairs`** knows which characters look the same beside each other as alone, see the next section.
- **Not in the first half second of a font.** The engine keeps megabytes for a while for each image that it makes. A size that the zoom only goes through is not worth them. A text that is only looked at, without painting it a second time, gets none either.
- **The order of the letters stays.** Where two touch, the later one covers the earlier one, as in a paragraph. The images are drawn one after another, so that a letter goes into a later pass when its neighbor in front comes from a later image. Where a line reaches into the one above it, what was collected is drawn first.
- **`PlacedPaint`** is the layer that the text is painted in. Where a letter lies behind a whole pixel of the screen decides which of its images is right. What is around the editor can move without painting it again, so the place is read from the parents of the layer each time that the layers are put together. The atlas is used only if all parents are known and the scale is the one of the font. Else the text comes from paragraphs, for example when it is turned, scaled, faded or filtered. A picture that nothing of the atlas can be in is the same everywhere, so that a move or a further step of a scale does not paint it again.
- **`toImage` between two frames** gets paragraphs, if the text is still the one that was painted last. If it has changed and waits for the next frame, the last picture is taken, whose letters are soft with another `pixelRatio`. So are those of `toImageSync` within a frame, before the painting: nothing tells a layer that it is not drawn for the window.
- **When something around the editor begins to scale, fade or turn,** the letters of the last place stay for a few pictures, a little soft, and each picture makes paragraphs for one millisecond. A line that is ready is shown at once. All paragraphs in one picture took 28 to 30 ms. A `SnapshotWidget` takes the picture that is there.

## Which text stays a paragraph

- A font that is not monospace, any `fontLigatures` but "off", and space between letters. Only the engine knows how these look.
- A piece with a character that is not one cell wide, such as Chinese, emoji, marks of their own and tabs that are shown.
- A line from right to left.
- A letter that needs more room than a slot has.
- **Two characters that change each other.** JetBrains Mono lowers a backtick behind a capital letter and behind another backtick, also with its ligatures off, most likely by its `ccmp`. The engine does not say which glyphs it drew. So each pair is drawn together and apart, small, once for each face of a font, and compared when a text has it for the first time. A piece with a pair that differs stays a paragraph. A change that needs three characters would not be found. No font is known that has one with its ligatures off.
- A piece of more than 240 characters. The engine adds up the widths with small errors: of 48 sizes and scales none had a letter beside its place up to 250 characters, one had at 300 and nine at 400, by a quarter of a pixel, and the last letters of 9000 stand 5 to 9 points beside their cells. A line is divided at the first space behind 200 characters, so that this is a text without a space, or a long line of short words with letters such as the Cyrillic ones, which is not divided there.
- **A letter that a font makes of two glyphs,** such as ế in Menlo. The engine rounds the place of each by itself, so that the mark moves against its letter by a pixel somewhere between two whole ones. Each letter that is not ASCII is therefore drawn at both ends of what shares a slot, and stays a paragraph if these differ. So Vietnamese in Menlo is as fast as before and no faster. With Consolas and with the font of the tests it comes from the atlas. Better would be the fraction of the line as a part of the key.
- All of them, if the letters that are compared do not look as the paragraphs do, see the next section.

Ligatures would need shaped groups of letters as keys. The minimap needs none of this.

## What it repeats of the engine

An engine that draws in another way cannot make the text wrong, only slower: 16 usual letters of each font are compared with paragraphs, on dark and on light ground, just before, at and just behind the place between two pixels. If one differs by more than 2 of 255 nothing is drawn from the atlas. `glyph_atlas_test.dart` fails then.

- Sideways the place of a letter is rounded to quarters of a pixel, down from x + 1/8. Downwards it is rounded to a whole pixel.
- The baseline is painted at a whole point, see "The text" in [view.md](view.md). Both the atlas and the paragraphs take that one (`paintedBaseline`), so that the font of a letter does not change its row.
- A baseline just between two pixels goes down. Which way is found out by the comparison. Each line that is so close to it is moved by 1/64 of a pixel to its side, because the small numbers of the engine could decide for each line in another way. A line of the editor seldom needs it: its baseline is already 1/256 of a pixel lower.
- `SnapshotWidget` takes its picture at the scale of the window from offset 0. If the scale changes in the same frame the picture is soft.

**One thing is not equal:** a letter that is just between two quarters of a pixel can stand a quarter of a pixel beside. The last bits of the engine's numbers decide there, and they depend on how it has added up the places. An editor that begins at 20.3 points with 125% is such a case. Of 300 random sizes, scales and places with 9 lines of 180 characters, 17 had some of these letters, and the others none. With 25 usual sizes and scales in each of five fonts none had one. Nobody sees that. A test has such a case by itself.

## Few images, for the memory

The atlas itself is small. What takes memory is each image that is made to look at letters: the engine keeps what it needed for a while, and so does Dart with the pixels that it has read. So few are made:

- Of the characters beside each other only those pairs are compared that a text has, not all 9025 of ASCII. Until then such a text is a paragraph, with the same pixels.
- A comparison draws both of its sides, or all of its strips, into one image.
- A new image gets up to 128 letters. With 64 there were more images, and it took 4 to 13 MB more after the first letters.

To compare with the graphics (`BlendMode.difference`, all differences added up in one small image) was tried in place of reading the pixels. It took more memory, not less.

## How it is compared

`flutter test` runs `glyph_atlas_test.dart`, `glyph_sheet_test.dart`, `glyph_pairs_test.dart` and `placed_paint_test.dart` on Linux, macOS and Windows in the jobs that exist. They compare whole pictures with and without the atlas: 36 sizes and scales, each kind of parent, lines that overlap, other fonts, themes, zoom, and more letters than there is room for. At most 1 of 255 is different, where a pixel is rounded once more.

That engine is not the one of an application. `packages/fonaco/test/app_pixels.dart` makes the same comparison in one, with the fonts of the system. By it: on Windows 160 of 160 cases are equal, byte for byte. On macOS with Metal all 192 are right: 68 are equal, and in the others at most 40 color values are different, by 1 of 255. For the version of the trial that had all that is above but the pairs: on Linux with Impeller 128 of 128 equal, and with Skia, CanvasKit and Skwasm at most 1 of 255.

**Run it again after a change of what is drawn from the atlas, and after an update of Flutter.** No job does it, as it needs a window and graphics. `APP` is a new directory outside of the repository:

```sh
flutter create --empty --platforms=windows,macos,linux,web --project-name pixels APP
python3 packages/fonaco/test/app_pixels.py APP
cd APP
flutter run --release -d macos     # or windows, linux
flutter run --release -d chrome    # with --wasm for Skwasm
```

It writes a line `ATLAS font|scale|size|light|pieces|paragraphs|trusted|bytes|different|most` for each case and ends with `ATLAS END`. Right is a case whose last number is at most 1, and it says something only if pieces came from the atlas. A run without `ATLAS END` says nothing.

`--dart-define=fonaco.glyphAtlas=false` turns the atlas off in an application, to compare or to measure.

## Another scale, and a lost graphics device

**A window that goes to a screen with another scale** was not tried with a second screen, as no machine had one. In its place the scale of the one screen of a Windows machine was changed seven times while the editor was open, 100, 125, 150, 175 and 200%, with Consolas: Windows sends the window the same message for both. Pictures of the window right after each change, at rest, after the text was painted from the new atlas and in another size were equal to those without the atlas, byte for byte. One pair of 65 was taken during the change and shows the old scale in one of the two. A test does the same with five changes.

**A lost graphics device was read and not tried on a machine.** In Flutter 3.50.3, below `engine/src/flutter/shell/platform`:

- Windows: a picture that cannot be shown is only written to the log (`windows/egl/surface.cc:59`), and the frame ends there (`windows/compositor_opengl.cc:250`). The contexts are made once (`windows/egl/manager.cc:295`) and never again. Nothing asks for `EGL_CONTEXT_LOST`.
- Linux: the contexts are made once (`linux/fl_opengl_manager.cc:76`), and nothing asks whether the device was reset.

So a whole window of Flutter most likely stays as it was, with the atlas or without. What is ours has tests: when all images are gone the text comes from paragraphs, with the same pixels, and the atlas fills again. When an image cannot be made nothing is drawn from it, and the next picture asks again. A fault of the program is told once and ends the atlas. If a driver came back with an image that has lost what was in it, nothing would tell us.

In a browser it was tried, with the trial, on 2026-12-29: a page lost all its WebGL contexts and got back those that it still used (`WEBGL_lose_context`, CanvasKit and Skwasm). Before, meanwhile and after further scrolling the text was as without the atlas, at most 1 of 255 beside it.

## What is worse than without it

The layer of the text looks at its place in each frame (`PlacedLayer.alwaysNeedsAddToScene`). So the layers around the editor are given to the engine again in each frame of anything else in the window, and not kept from the frame before. At rest there is no frame. What it costs with an animation beside the editor is not measured.

The numbers are in [speed.md](speed.md), "Text from an atlas of glyphs".

- The start of a scale, a fade or a turn around the editor, on a Mac. The letters are a little soft meanwhile.
- Memory in some cases.
- No gain: Vietnamese in Menlo, Chinese, and the steps of the zoom.

Not tried: a phone.
