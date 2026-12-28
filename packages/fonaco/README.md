# fonaco

The Flutter view of the editor, built on [`donaco`](../donaco): painting, text input, mouse and scrolling.

Call `initializePlatform()` once, before anything of the editor is used. Then make the `EditorServices`, which all editors of the application share, a `CodeEditor` with a text, and show it with `CodeEditorView`. The services need `systemClipboard`, which has only text, or a clipboard of the application, which can take the colors too, `SystemFontMeasurements`, `scheduleAtNextFrame` and a theme.

Most features of VS Code are not ported yet. See the [ledger](../../port/README.md) for the state of each module.
