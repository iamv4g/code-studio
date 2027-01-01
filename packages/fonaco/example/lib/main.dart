import 'package:avide_textmate/avide_textmate.dart';
import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:fonaco/fonaco.dart';

import 'coloring.dart';
import 'samples.dart';
import 'themes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initializePlatform();
  runApp(const ExampleApp());
}

class const ExampleApp({super.key}) extends StatefulWidget {
  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  // What the editors share.
  final _themes = Themes();
  final _fonts = SystemFontMeasurements();
  late final _services = EditorServices(
    fontMeasurements: _fonts,
    themes: _themes,
    scheduleAtNextAnimationFrame: scheduleAtNextFrame,
    clipboard: systemClipboard,
    expressionSearcher: expressionSearcherInBackground,
    announce: announceToScreenReader,
  );

  /// Made in [initState], because no text asks for it.
  late final TextMateColoring _coloring;
  late final IDisposable _themeListener;

  /// Those that were opened. A text stays when another one is shown, with what was
  /// typed and what can be undone.
  final _texts = <Sample, ITextModel>{};

  /// Where the user was in each text.
  final _states = <(CodeEditor, Sample), EditorViewState>{};

  late final List<CodeEditor> _editors = [_createEditor()];
  Sample _sample = .small;
  bool _isWrapped = false;

  EditorOptions get _options =>
      EditorOptions(fontFamily: 'Menlo', wordWrap: _isWrapped ? .on : .off);

  ITextModel _textOf(Sample sample) => _texts[sample] ??= _services.createText(
    sample.create(),
    language: sample.languageId,
  );

  CodeEditor _createEditor() =>
      CodeEditor(_services, text: _textOf(_sample), options: _options);

  @override
  void initState() {
    super.initState();
    _coloring = createColoring(_services);
    // Whoever changes the theme: the code changes with it.
    _themeListener = _themes.onDidColorThemeChange.listen(
      (theme) => _coloring.theme = codeColorsOf(theme),
    );
  }

  @override
  void dispose() {
    // The widgets are gone here. The other way round than they were made.
    for (final editor in _editors) {
      editor.dispose();
    }
    for (final text in _texts.values) {
      text.dispose();
    }
    _themeListener.dispose();
    _coloring.dispose();
    _services.dispose();
    _fonts.dispose();
    _themes.dispose();
    super.dispose();
  }

  void _open(Sample sample) {
    for (final editor in _editors) {
      _states[(editor, _sample)] = editor.saveViewState();
      editor.setText(_textOf(sample));
      if (_states[(editor, sample)] case final state?) {
        editor.restoreViewState(state);
      }
    }
    setState(() => _sample = sample);
  }

  void _toggleSplit() {
    setState(() {
      if (_editors.length == 1) {
        _editors.add(_createEditor());
      } else {
        final editor = _editors.removeLast();
        _states.removeWhere((key, _) => key.$1 == editor);
        // Its widget goes in the next frame.
        WidgetsBinding.instance.addPostFrameCallback((_) => editor.dispose());
      }
    });
  }

  void _toggleWrapping() {
    setState(() => _isWrapped = !_isWrapped);
    for (final editor in _editors) {
      editor.updateOptions(_options);
    }
  }

  /// What an item of the Edit menu does: [inField] in a text field that has the
  /// focus, also in one inside of an editor, and else [inEditor] in the editor that
  /// has it or had it last.
  VoidCallback _edit(
    Intent inField,
    void Function(CodeEditor editor) inEditor,
  ) => () {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorStateOfType<EditableTextState>() != null) {
      Actions.maybeInvoke(focused!, inField);
    } else {
      // The editor that had the focus last can have been closed.
      inEditor(_services.activeEditor ?? _editors.first);
    }
  };

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'fonaco',
    color: const Color(0xFF1E1E1E),
    debugShowCheckedModeBanner: false,
    // The editor has keys of its own for what WidgetsApp would do with them.
    shortcuts: const {},
    builder: (context, _) => PlatformMenuBar(
      menus: defaultTargetPlatform == .macOS ? _menus : const [],
      child: DefaultTextStyle(
        style: TextStyle(
          color: Color(_themes.isDark ? 0xFFCCCCCC : 0xFF333333),
          fontSize: 12,
        ),
        child: ColoredBox(
          color: Color(_themes.isDark ? 0xFF252526 : 0xFFF3F3F3),
          child: Column(
            children: [
              _buildBar(),
              Expanded(
                child: Row(
                  children: [
                    for (final (index, editor) in _editors.indexed)
                      Expanded(
                        child: CodeEditorView(
                          key: ObjectKey(editor),
                          editor: editor,
                          autofocus: index == 0,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildBar() => Wrap(
    children: [
      for (final sample in Sample.values)
        _Button(
          sample.label,
          isOn: sample == _sample,
          onPressed: () => _open(sample),
        ),
      _Button('Split', isOn: _editors.length > 1, onPressed: _toggleSplit),
      _Button('Wrap', isOn: _isWrapped, onPressed: _toggleWrapping),
      _Button(
        'Dark',
        isOn: _themes.isDark,
        onPressed: () => setState(_themes.toggle),
      ),
      _Button('A−', onPressed: () => editorZoom.level--),
      _Button('A+', onPressed: () => editorZoom.level++),
      _Field(isDark: _themes.isDark),
    ],
  );

  /// Without this, macOS has an Edit menu that knows nothing of the editor.
  ///
  /// A key with Cmd comes to Flutter first, and to the menu only if nothing there
  /// took it. So a key of the editor or of a field never runs here as well. The
  /// shortcuts show the keys, and work while neither of them has the focus.
  List<PlatformMenuItem> get _menus => [
    const PlatformMenu(
      label: 'fonaco',
      menus: [PlatformProvidedMenuItem(type: .quit)],
    ),
    PlatformMenu(
      label: 'Edit',
      menus: [
        PlatformMenuItemGroup(
          members: [
            PlatformMenuItem(
              label: 'Undo',
              shortcut: const SingleActivator(.keyZ, meta: true),
              onSelected: _edit(
                const UndoTextIntent(.toolbar),
                (editor) => editor.runCommand('undo'),
              ),
            ),
            PlatformMenuItem(
              label: 'Redo',
              shortcut: const SingleActivator(.keyZ, meta: true, shift: true),
              onSelected: _edit(
                const RedoTextIntent(.toolbar),
                (editor) => editor.runCommand('redo'),
              ),
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: [
            PlatformMenuItem(
              label: 'Cut',
              shortcut: const SingleActivator(.keyX, meta: true),
              onSelected: _edit(
                const CopySelectionTextIntent.cut(.toolbar),
                (editor) => editor.cutToClipboard(),
              ),
            ),
            PlatformMenuItem(
              label: 'Copy',
              shortcut: const SingleActivator(.keyC, meta: true),
              onSelected: _edit(
                CopySelectionTextIntent.copy,
                (editor) => editor.copyToClipboard(),
              ),
            ),
            PlatformMenuItem(
              label: 'Paste',
              shortcut: const SingleActivator(.keyV, meta: true),
              onSelected: _edit(
                const PasteTextIntent(.toolbar),
                (editor) => editor.pasteFromClipboard(),
              ),
            ),
          ],
        ),
        PlatformMenuItem(
          label: 'Select All',
          shortcut: const SingleActivator(.keyA, meta: true),
          onSelected: _edit(
            const SelectAllTextIntent(.toolbar),
            (editor) => editor.runCommand('editor.action.selectAll'),
          ),
        ),
      ],
    ),
  ];
}

/// Takes no focus, so that the editor keeps it.
class const _Button(
  final String label, {
  required final VoidCallback onPressed,
  final bool isOn = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: isOn,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onPressed,
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: isOn ? const TextStyle(fontWeight: .bold) : null,
          ),
        ),
      ),
    ),
  );
}

/// A text field of the application, for which the Edit menu works too.
class const _Field({required final bool isDark}) extends StatefulWidget {
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  final _text = TextEditingController(text: 'a text field');
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: _focusNode.requestFocus,
    child: Container(
      width: 140,
      margin: const .all(4),
      padding: const .all(4),
      color: Color(widget.isDark ? 0xFF3C3C3C : 0xFFFFFFFF),
      child: EditableText(
        controller: _text,
        focusNode: _focusNode,
        style: DefaultTextStyle.of(context).style,
        cursorColor: const Color(0xFF007ACC),
        backgroundCursorColor: const Color(0xFF808080),
        selectionColor: const Color(0x66007ACC),
      ),
    ),
  );
}
