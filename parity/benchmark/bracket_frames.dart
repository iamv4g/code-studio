import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';

import 'measure.dart';

/// The same work as in `bracket_frames.ts`: one cursor that moves in a large text with
/// deep brackets, through a whole editor, with and without the frames around them.
void main() {
  const lines = 100000;
  const depth = 25;
  final services = EditorServices(
    fontMeasurements: _Font(),
    themes: const _Themes(),
    scheduleAtNextAnimationFrame: (_) => Disposable.none,
    clipboard: PlainTextClipboard(
      read: () => throw UnimplementedError(),
      write: (_) => throw UnimplementedError(),
    ),
    contributions: [_frames],
  );
  services.languages.registerLanguage(
    const LanguageExtensionPoint(id: 'brackets'),
  );
  services.languageConfigurations.register(
    'brackets',
    const LanguageConfiguration(
      brackets: [(open: '(', close: ')'), (open: '{', close: '}')],
    ),
  );
  final text = services.createText(
    [
      for (var i = 0; i < lines; i += 2 * depth) ...[
        for (var j = 0; j < depth; j++) '${' ' * j}call$j(a, {',
        for (var j = depth - 1; j >= 0; j--) '${' ' * j}}, b);',
      ],
    ].join('\n'),
    language: 'brackets',
  );
  final editor = CodeEditor(services, text: text);
  editor.viewModel.hasWidgetFocus = true;

  // In the middle of the text, inside of 38 pairs.
  const line = lines ~/ 2 + 20;
  const a = Position(line, 20);
  void moves(String name, Position b) => measure(name, 2, (_) {
    editor
      ..position = b
      ..position = a;
  });

  const samePair = Position(line, 21);
  const nextPair = Position(line + 1, 21);
  void rows(String name) {
    moves('$name, in the same pair', samePair);
    moves('$name, to another pair', nextPair);
  }

  editor.updateOptions(EditorOptions(matchBrackets: .never));
  rows('no frames');
  editor.updateOptions(EditorOptions(matchBrackets: .always));
  _isHeld = true;
  rows('a held key');
  editor.getContribution(_frames)!.update(); // ends the pause
  _isHeld = false;
  rows('frames');
  final frames = [
    for (final decoration in text.getAllDecorations())
      if (decoration.options.className == 'bracket-match')
        decoration.range.startLineNumber,
  ];
  check('frames', frames.reduce((a, b) => a + b));
  editor.dispose();
  text.dispose();
  services.dispose();
}

/// Whether each move comes right after the one before.
bool _isHeld = false;

final _frames = EditorContribution(
  (editor) => BracketFrames(editor, sinceMove: const _SinceMove()),
);

class const _SinceMove() implements Stopwatch {
  @override
  Duration get elapsed => _isHeld ? .zero : const Duration(seconds: 1);

  @override
  void start() {}

  @override
  void reset() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createFontInfo(19);
}

/// A theme without colors.
class const _Themes() implements IThemeService {
  @override
  IColorTheme get colorTheme => const _Theme();

  @override
  Event<IColorTheme> get onDidColorThemeChange => .none;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class const _Theme() implements IColorTheme {
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
