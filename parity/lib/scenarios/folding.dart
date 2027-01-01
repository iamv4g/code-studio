import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';

import '../cursor_setup.dart' show createFontInfo;
import '../scenario.dart';
import 'find_model.dart' show PendingWork, runWithTimers;

/// Covers folding in an editor: all commands, edits, cursors in lines that are hidden,
/// the options, another text, and a state that is saved and restored. Looked at is what
/// stands at the end of each step. What comes when, and what is scrolled, are not.
class FoldingScenario extends Scenario {
  const FoldingScenario();

  @override
  String get name => 'folding';

  static const _lines = [
    ...['a', 'b', '  a', '  a', '    b', '    c', '', '/* x', '  /* y', '*/'],
    ...['#region', '#endregion', '  #region', '  #endregion'],
  ];
  static const _kinds = ['comment', 'imports', 'region', null];
  static const _commands = [
    ...['unfold', 'fold', 'fold', 'unfoldRecursively', 'foldRecursively'],
    ...['toggleFold', 'toggleFoldRecursively', 'foldAll', 'unfoldAll'],
    ...['foldAllBlockComments', 'foldAllMarkerRegions'],
    ...['unfoldAllMarkerRegions', 'foldAllExcept', 'unfoldAllExcept'],
    ...['gotoParentFold', 'gotoPreviousFold', 'gotoNextFold'],
    ...['createFoldingRangeFromSelection', 'createFoldingRangeFromSelection'],
    ...['removeManualFoldingRanges', 'toggleImportFold'],
    ...['foldLevel1', 'foldLevel2', 'foldLevel3', 'foldLevel7'],
  ];

  static List<int> _selection(Rng rng) =>
      switch ((1 + rng.below(18), 1 + rng.below(4))) {
        (final line, final column) =>
          rng.below(2) == 0
              ? [line, column, 1 + rng.below(18), 1 + rng.below(4)]
              : [line, column, line, column],
      };

  static Map<String, Object?> _options(Rng rng) => switch (rng.below(5)) {
    0 => {'folding': rng.below(3) != 0},
    1 => {'foldingStrategy': rng.below(2) == 0 ? 'auto' : 'indentation'},
    2 => {
      'showFoldingControls': ['always', 'never', 'mouseover'][rng.below(3)],
    },
    3 => {'foldingHighlight': rng.below(2) == 0},
    _ => {'foldingImportsByDefault': rng.below(3) != 0},
  };

  @override
  Object? generate(Rng rng) {
    String text(int length) =>
        [for (var i = length; i > 0; i--) _lines[rng.below(_lines.length)]]
            .join('\n');
    Object? arguments() => rng.below(2) == 0
        ? null
        : {
            if (rng.below(3) != 0) 'levels': rng.below(4),
            if (rng.below(2) == 0)
              'direction': rng.below(2) == 0 ? 'up' : 'down',
            if (rng.below(3) == 0)
              'selectionLines': [
                for (var i = rng.below(3); i > 0; i--) rng.below(18),
              ],
          };
    return {
      'texts': [for (var i = 0; i < 2; i++) text(4 + rng.below(15))],
      'ranges': [
        for (var i = rng.below(8); i > 0; i--)
          switch (1 + rng.below(16)) {
            final start => [
              start,
              start + 1 + rng.below(6),
              _kinds[rng.below(_kinds.length)],
            ],
          },
      ],
      'options': {for (var i = rng.below(3); i > 0; i--) ..._options(rng)},
      'steps': [
        for (var i = 3 + rng.below(14); i > 0; i--)
          switch (rng.below(24)) {
            < 4 => [
              'select',
              [for (var i = 1 + rng.below(3); i > 0; i--) _selection(rng)],
            ],
            < 8 => [
              'edit',
              _selection(rng),
              rng.below(3) == 0 ? 'x' : text(rng.below(4)),
            ],
            8 => ['undo'],
            9 || 10 => ['options', _options(rng)],
            11 || 12 => ['text', rng.below(2)],
            13 => ['save'],
            14 => ['restore'],
            _ => switch ('editor.${_commands[rng.below(_commands.length)]}') {
              final id => [
                'command',
                id,
                if (const ['editor.fold', 'editor.unfold'].contains(id))
                  arguments(),
              ],
            },
          },
      ],
    };
  }

  @override
  Object? run(Object? input) =>
      runWithTimers((work) => _run(input! as Map<String, Object?>, work));

  Object? _run(Map<String, Object?> input, PendingWork work) {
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
        contributions: const [FoldingController.contribution],
      ),
    );
    const languages = ['indented', 'known'];
    for (final id in languages) {
      store
        ..add(services.languages.registerLanguage(.new(id: id)))
        ..add(
          services.languageConfigurations.register(
            id,
            LanguageConfiguration(
              comments: const .new(blockComment: (open: '/*', close: '*/')),
              folding: FoldingRules(
                markers: FoldingMarkers(
                  start: RegExp(r'^\s*#region\b'),
                  end: RegExp(r'^\s*#endregion\b'),
                ),
              ),
            ),
          ),
        );
    }
    store.add(
      services.languageFeatures.foldingRange.register(
        const LanguageFilter(language: 'known'),
        _Provider([
          for (final range in input['ranges']! as List<Object?>)
            if (range case [final int start, final int end, final String? kind])
              FoldingRange(
                start,
                end,
                kind: kind == null ? null : FoldingRangeKind(kind),
              ),
        ]),
      ),
    );
    final texts = [
      for (final (i, text) in (input['texts']! as List<Object?>).indexed)
        services.createText(text! as String, language: languages[i]),
    ];
    final editor = CodeEditor(
      services,
      options: .fromJson(input['options']! as Map<String, Object?>),
    )..setText(texts.first);
    // An undo gives the cursors back only then.
    editor.viewModel.hasFocus = true;
    final folding = editor.getContribution(FoldingController.contribution)!;
    final states = <int, FoldingViewState?>{};

    void run(List<Object?> step) {
      final index = texts.indexOf(editor.text);
      switch (step) {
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
        case ['text', final int index]:
          editor.setText(texts[index]);
          editor.viewModel.hasFocus = true;
        case ['save']:
          states[index] = folding.saveViewState();
        case ['restore']:
          if (states[index] case final state?) folding.restoreViewState(state);
        case ['command', final String id, ...final arguments]:
          services.commands.execute(id, editor, arguments.firstOrNull);
        default:
          throw ArgumentError.value(step, 'step');
      }
    }

    work.finish();
    final results = <Object?>[];
    for (final step in input['steps']! as List<Object?>) {
      run(step! as List<Object?>);
      work.finish();
      final model = folding.getModel() as FoldingModel?;
      results.add([
        if (model == null) null else '${model.regions}',
        [
          for (final ModelDecoration(:range, :options)
              in editor.text.getAllDecorations())
            if (options.description.startsWith('folding-'))
              [
                range,
                options.description,
                options.stickiness.index,
                options.firstLineDecorationClassName,
                options.className,
                options.afterContentClassName,
                options.linesDecorationsTooltip,
                options.isWholeLine,
                options.minimap != null,
              ].map((part) => part ?? '').join('|'),
        ]..sort(),
        [for (final selection in editor.selections) '$selection'],
        [
          for (var line = 1; line <= editor.text.lineCount; line++)
            if (!editor.viewModel.coordinatesConverter.modelPositionIsVisible(
              Position(line, 1),
            ))
              line,
        ],
      ]);
    }
    editor.dispose();
    for (final text in texts) {
      text.dispose();
    }
    store.dispose();
    return results;
  }
}

class _Provider(final List<FoldingRange> _ranges)
    with FoldingRangeProviderDefaults {
  @override
  List<FoldingRange> provideFoldingRanges(
    ITextModel model,
    CancellationToken token,
  ) => _ranges;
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
