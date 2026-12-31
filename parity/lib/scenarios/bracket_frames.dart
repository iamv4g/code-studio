import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';

import '../cursor_setup.dart' show createFontInfo;
import '../scenario.dart';

/// Covers the frames of `contrib/bracketMatching` in an editor: which brackets have one
/// for the cursors, the option, the focus and the text that it has after each step. When
/// they come is not looked at, as the port shows some of them sooner.
class BracketFramesScenario extends Scenario {
  const BracketFramesScenario();

  @override
  String get name => 'bracketFrames';

  static const _pieces = [
    ...['(', ')', '(', ')', '{', '}', '()', '(a)', '{b}', 'begin', 'end'],
    ...[' ', 'a', 'xy', '😀', ' begin ', ' end '],
  ];
  static const _options = ['never', 'near', 'always', 'always'];

  static List<int> _selection(Rng rng) =>
      switch ((1 + rng.below(4), 1 + rng.below(16))) {
        (final line, final column) =>
          rng.below(4) == 0
              ? [line, column, 1 + rng.below(4), 1 + rng.below(16)]
              : [line, column, line, column],
      };

  @override
  Object? generate(Rng rng) {
    String text(int length) => [
      for (var i = rng.below(length); i > 0; i--)
        _pieces[rng.below(_pieces.length)],
    ].join();
    return {
      'texts': [
        for (var i = 0; i < 2; i++)
          [for (var i = 1 + rng.below(4); i > 0; i--) text(9)].join('\n'),
      ],
      'options': {
        if (rng.below(3) == 0) 'matchBrackets': _options[rng.below(4)],
      },
      'steps': [
        for (var i = 3 + rng.below(12); i > 0; i--)
          switch (rng.below(20)) {
            < 12 => [
              'select',
              rng.below(40) == 0
                  ? [
                      for (var i = 0, n = 99 + rng.below(3); i < n; i++)
                        [1, 1 + i, 1, 1 + i],
                    ]
                  : [
                      for (var i = 1 + rng.below(4); i > 0; i--)
                        _selection(rng),
                    ],
            ],
            < 15 => [
              'edit',
              switch (_selection(rng)) {
                [final line, final column, _, _] => [
                  line,
                  column,
                  line,
                  column + rng.below(3),
                ],
                final range => range,
              },
              // Long enough for more than 100 cursors.
              rng.below(8) == 0 ? '()a' * 40 : text(3),
            ],
            15 => ['undo'],
            16 => [
              'options',
              {'matchBrackets': _options[rng.below(4)]},
            ],
            17 || 18 => ['focus', rng.below(3) != 0],
            _ => ['text', rng.below(2)],
          },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final store = DisposableStore();
    final services = store.add(
      EditorServices(
        fontMeasurements: store.add(_Font()),
        themes: const _Themes(),
        scheduleAtNextAnimationFrame: (_) => Disposable.none,
        clipboard: PlainTextClipboard(
          read: () => throw UnimplementedError(),
          write: (_) => throw UnimplementedError(),
        ),
      ),
    );
    store
      ..add(
        services.languages.registerLanguage(
          const LanguageExtensionPoint(id: 'brackets'),
        ),
      )
      ..add(
        services.languageConfigurations.register(
          'brackets',
          const LanguageConfiguration(
            brackets: [
              (open: '(', close: ')'),
              (open: '{', close: '}'),
              (open: 'begin', close: 'end'),
            ],
          ),
        ),
      );
    final texts = [
      for (final text in input['texts']! as List<Object?>)
        services.createText(text! as String, language: 'brackets'),
    ];
    final editor = CodeEditor(
      services,
      options: .fromJson(input['options']! as Map<String, Object?>),
    )..setText(texts.first);
    var hasFocus = true;
    void keepFocus() {
      if (editor.hasWidgetFocus != hasFocus) {
        editor.viewModel.hasWidgetFocus = hasFocus;
      }
    }

    keepFocus();
    final frames = editor.getContribution(BracketFrames.contribution)!;
    try {
      return [
        for (final step in input['steps']! as List<Object?>)
          () {
            switch (step! as List<Object?>) {
              case ['select', final List<Object?> selections]:
                editor.selections = [
                  for (final selection in selections)
                    if ((selection! as List).cast<int>() case [
                      final line,
                      final column,
                      final endLine,
                      final endColumn,
                    ])
                      Selection(line, column, endLine, endColumn),
                ];
              case [
                'edit',
                [
                  final int line,
                  final int column,
                  final int endLine,
                  final int endColumn,
                ],
                final String inserted,
              ]:
                editor.edit([
                  SingleEditOperation(
                    range: Range(line, column, endLine, endColumn),
                    text: inserted,
                  ),
                ], source: 'test');
              case ['undo']:
                editor.text.undo();
              case ['options', final Map<String, Object?> options]:
                editor.updateOptions(.fromJson(options));
              case ['focus', final bool value]:
                hasFocus = value;
                keepFocus();
              case ['text', final int index]:
                editor.setText(texts[index]);
                keepFocus();
              case final step:
                throw ArgumentError.value(step, 'step');
            }
            frames.update();
            return [
              for (final decoration in editor.text.getAllDecorations())
                if (decoration.options.className == 'bracket-match')
                  '${decoration.range} '
                      '${decoration.options.overviewRuler?.position == .center}',
            ]..sort();
          }(),
      ];
    } finally {
      editor.dispose();
      for (final text in texts) {
        text.dispose();
      }
      store.dispose();
    }
  }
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
