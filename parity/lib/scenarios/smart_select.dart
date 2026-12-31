import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/smart_select/browser/smart_select.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;
import 'lines_operations.dart' show LinesEditor;

/// Answers for each position with the same ranges.
class const _Provider(final List<List<int>> _ranges)
    implements ISelectionRangeProvider {
  @override
  List<List<Range>> provideSelectionRanges(
    ITextModel model,
    List<Position> positions,
    CancellationToken token,
  ) {
    Position at(int line, int column) {
      final lineNumber = 1 + line % model.lineCount;
      return Position(
        lineNumber,
        1 + column % model.getLineMaxColumn(lineNumber),
      );
    }

    final ranges = [
      for (final [line, column, lines, endColumn] in _ranges)
        Range.fromPositions(at(line, column), at(line + lines, endColumn)),
    ];
    return [for (final _ in positions) ranges];
  }
}

/// Covers `contrib/smartSelect`: expands and shrinks the selections of several
/// cursors in a view model.
class SmartSelectScenario extends Scenario {
  const SmartSelectScenario();

  @override
  String get name => 'smartSelect';

  static const _texts = [
    ...['(', ')', '(', ')', '{', '}', '{', '}', '()', '[', ']', 'begin', 'end'],
    ...[' ', ' ', '  ', '\t', 'a', 'fooBar', 'FOOBar', 'snake_case', 'a-b'],
    ...['_', '-', 'ABc1De', '😀', 'Việt', ';', '=', '\u00a0'],
  ];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    List<int> range() => [
      rng.below(6),
      rng.below(20),
      rng.below(rng.below(3) == 0 ? 4 : 1),
      rng.below(20),
    ];
    return {
      'lines': [
        for (var i = 1 + rng.below(6); i > 0; i--)
          [
            '  ' * rng.below(3),
            for (var j = rng.below(6); j > 0; j--) pick(_texts),
          ].join(),
      ],
      'eol': rng.below(4) == 0 ? '\r\n' : '\n',
      'options': {
        if (rng.below(3) == 0)
          'smartSelect': {
            'selectLeadingAndTrailingWhitespace': rng.below(2) == 0,
            'selectSubwords': rng.below(2) == 0,
          },
        if (rng.below(6) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
      },
      'providers': [
        if (rng.below(3) == 0)
          for (var i = 1 + rng.below(2); i > 0; i--)
            [for (var j = rng.below(6); j > 0; j--) range()],
      ],
      'steps': [
        for (var i = 1 + rng.below(3); i > 0; i--) ...[
          [
            'select',
            [
              for (var j = 1 + rng.below(rng.below(2) == 0 ? 4 : 1); j > 0; j--)
                switch (range()) {
                  final numbers when rng.below(3) == 0 => numbers,
                  [final line, final column, ...] => [line, column, 0, column],
                  _ => throw StateError('Four numbers'),
                },
            ],
          ],
          for (var j = 1 + rng.below(9); j > 0; j--)
            [
              rng.below(4) == 0
                  ? SmartSelectCommands.shrink.id
                  : SmartSelectCommands.expand.id,
              null,
            ],
          if (rng.below(6) == 0)
            [
              'type',
              pick(const ['x', '(', '\n']),
            ],
          if (rng.below(6) == 0) ['undo', null],
        ],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    const configuration = LanguageConfiguration(
      brackets: [
        (open: '(', close: ')'),
        (open: '{', close: '}'),
        (open: '[', close: ']'),
        (open: 'begin', close: 'end'),
      ],
    );
    final service = TwoLanguages(const [configuration, configuration]);
    final model = createModel(
      (input['lines']! as List<Object?>).join(input['eol']! as String),
      service,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel..hasFocus = true;
    try {
      final editor = LinesEditor(
        model,
        viewModel,
        commands: SmartSelectCommands.all,
      );
      final registry = editor.languageFeatures.selectionRange;
      for (final ranges in input['providers']! as List<Object?>) {
        registry.register(
          const LanguageFilter(language: '*'),
          _Provider([
            for (final range in ranges! as List<Object?>)
              (range! as List<Object?>).cast(),
          ]),
        );
      }
      return [
        for (final step in (input['steps']! as List).cast<List<Object?>>()) ...[
          if (step.first == 'type')
            for (final ranges in provideSelectionRanges(
              registry,
              model,
              [
                for (final selection in viewModel.selections)
                  selection.position,
              ],
              viewModel.getEditorOption(.smartSelect),
              .none,
            ) as List<List<Range>>)
              [for (final range in ranges) '$range'],
          editor.run(step),
        ],
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
