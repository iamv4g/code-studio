import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/hidden_range_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';

import '../cursor_setup.dart' show createModel;
import '../scenario.dart';
import 'indentation.dart' show TwoLanguages;

/// Covers the regions of a text through edits and all that folds them: which are there,
/// their decorations, the lines that they hide, who hears of it, and a state that is saved
/// and restored.
class FoldingModelScenario extends Scenario {
  const FoldingModelScenario();

  @override
  String get name => 'foldingModel';

  static const _lines = [
    ...['a', 'a', 'b', '  a', '  b', '  c', '    d', '    a', '      b', ''],
  ];

  /// What has a meaning before the regions after an edit are known.
  static const _works = {
    ...{'update', 'edit', 'undo', 'save', 'restore', 'adjust'},
  };

  @override
  Object? generate(Rng rng) {
    List<String> lines(int count) => [
      for (var i = count; i > 0; i--) _lines[rng.below(_lines.length)],
    ];
    List<int> places() => [
      for (var i = rng.below(3); i >= 0; i--) 1 + rng.below(20),
    ];
    List<Object?> selections() => [
      for (var i = rng.below(3); i >= 0; i--)
        switch ((1 + rng.below(20), 1 + rng.below(5))) {
          (final line, final column) =>
            rng.below(2) == 0
                ? [line, column, line, column]
                : [line, column, 1 + rng.below(20), 1 + rng.below(5)],
        },
    ];
    Object? levels() => rng.below(3) == 0 ? null : 1 + rng.below(3);
    bool isCollapsed() => rng.below(3) != 0;
    List<Object?> step() => switch (rng.below(21)) {
      < 4 => ['update', rng.below(3) == 0 ? null : selections()],
      < 8 => [
        'edit',
        () {
          final edits = <Object?>[];
          var line = 1 + rng.below(12);
          for (var k = rng.below(3); k >= 0; k--) {
            final end = line + rng.below(3) * rng.below(2);
            edits.add([
              [line, 1 + rng.below(4), end, 1 + rng.below(5)],
              lines(rng.below(4)).join('\n'),
            ]);
            line = end + 1 + rng.below(6);
          }
          return edits;
        }(),
      ],
      8 => ['undo'],
      9 => ['toggle', places(), levels()],
      10 => ['down', places(), levels(), isCollapsed()],
      11 => ['down', null, levels(), isCollapsed()],
      12 => ['up', places(), 1 + rng.below(3), isCollapsed()],
      13 => ['next', places(), isCollapsed()],
      14 => ['level', places(), 1 + rng.below(3), isCollapsed()],
      15 => ['rest', places(), isCollapsed()],
      16 => [if (rng.below(2) == 0) 'matching' else 'kind', isCollapsed()],
      17 => [
        'add',
        [
          for (final line in places()..sort())
            [line, line + 1 + rng.below(4) * rng.below(3)],
        ],
      ],
      18 => ['remove', selections()],
      19 => [if (rng.below(2) == 0) 'save' else 'restore'],
      _ => ['adjust', selections()],
    };
    return {
      'lines': lines(4 + rng.below(18)),
      'steps': [
        ['update', null],
        for (var i = 3 + rng.below(12); i > 0; i--) step(),
      ],
    };
  }

  static List<Selection> _toSelections(Object? selections) => [
    for (final selection in selections! as List<Object?>)
      if (selection case [
        final int line,
        final int column,
        final int endLine,
        final int endColumn,
      ])
        Selection(line, column, endLine, endColumn),
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages(const [.new(), .new()]);
    final text = createModel(
      (input['lines']! as List).join('\n'),
      service,
      languages: TwoLanguages.names,
    );
    final model = FoldingModel(text, _Decorations(text));
    final hidden = HiddenRangeModel(model);
    final log = <Object?>[];
    model.onDidChange.listen((_) => log.add('regions'));
    hidden.onDidChange.listen(
      (ranges) => log.add([
        for (final range in ranges)
          [range.startLineNumber, range.endLineNumber],
      ]),
    );
    text.onDidChangeContent.listen(hidden.follow);

    var hasEdits = true;
    void update([List<Selection>? selections]) {
      final found = computeRanges(text, offSide: false);
      model.update(
        .fromRanges([
          for (var i = 0; i < found.length; i++)
            FoldRange(
              found.getStartLineNumber(i),
              found.getEndLineNumber(i),
              kind: found.getStartLineNumber(i).isOdd
                  ? const FoldingRangeKind('odd')
                  : null,
            ),
        ]),
        selections == null ? null : SelectedLines(selections),
      );
      hasEdits = false;
    }

    var memento = <FoldMemento>[];
    Object? run(List<Object?> step) {
      if (hasEdits && !_works.contains(step.first)) update();
      List<int>? lines() => (step[1] as List<Object?>?)?.cast<int>();
      switch (step) {
        case ['update', null]:
          update();
        case ['update', final selections]:
          update(_toSelections(selections));
        case ['edit', final List<Object?> edits]:
          hasEdits = true;
          text.pushEditOperations(null, [
            for (final edit in edits)
              if (edit
                  case [
                    [
                      final int line,
                      final int column,
                      final int endLine,
                      final int endColumn,
                    ],
                    final String inserted,
                  ]
                  when endLine <= text.lineCount)
                SingleEditOperation(
                  range: Range(line, column, endLine, endColumn),
                  text: inserted,
                ),
          ], null);
        case ['undo']:
          hasEdits = true;
          text.undo();
        case ['toggle', _, final int? levels]:
          model.toggleAtLines(lines()!, levels: levels);
        case ['down', _, final int? levels, final bool isCollapsed]:
          model.setCollapsedDown(
            isCollapsed: isCollapsed,
            levels: levels,
            lineNumbers: lines(),
          );
        case ['up', _, final int levels, final bool isCollapsed]:
          model.setCollapsedUp(
            lines()!,
            isCollapsed: isCollapsed,
            levels: levels,
          );
        case ['next', _, final bool isCollapsed]:
          model.setNextCollapsed(lines()!, isCollapsed: isCollapsed);
        case ['level', _, final int level, final bool isCollapsed]:
          model.setCollapsedAtLevel(
            level,
            isCollapsed: isCollapsed,
            except: SelectedLines([
              for (final line in lines()!) Selection(line, 1, line, 1),
            ]),
          );
        case ['rest', _, final bool isCollapsed]:
          model.setCollapsedForRest(lines()!, isCollapsed: isCollapsed);
        case ['matching', final bool isCollapsed]:
          model.setCollapsedForMatchingLines(
            RegExp(r'^\s*[a-c]'),
            isCollapsed: isCollapsed,
          );
        case ['kind', final bool isCollapsed]:
          model.setCollapsedForKind(
            const FoldingRangeKind('odd'),
            isCollapsed: isCollapsed,
          );
        case ['add', final List<Object?> ranges]:
          model.addManualRanges([
            for (final range in ranges)
              if (range case [final int start, final int end])
                FoldRange(start, end, isCollapsed: true, source: .userDefined),
          ]);
        case ['remove', final selections]:
          model.removeManualRanges(_toSelections(selections));
        case ['save']:
          memento = model.getMemento();
          return [
            for (final state in memento)
              [
                state.startLineNumber,
                state.endLineNumber,
                state.isCollapsed,
                state.source.index,
                state.checksum,
              ],
          ];
        case ['restore']:
          model.applyMemento(memento);
        case ['adjust', final selections]:
          return hidden
              .adjustSelections([
                for (final selection in _toSelections(selections))
                  .fromRange(
                    text.validateRange(selection),
                    selection.direction,
                  ),
              ])
              ?.map((selection) => '$selection')
              .toList();
        default:
          throw ArgumentError.value(step, 'step');
      }
      return null;
    }

    final results = <Object?>[];
    for (final step in input['steps']! as List<Object?>) {
      final result = run(step! as List<Object?>);
      results.add([
        result,
        [...log],
        '${model.regions}',
        [
          for (final decoration in text.getAllDecorations())
            '${decoration.range} ${decoration.options.description}',
        ]..sort(),
        [
          for (var line = 1; line <= text.lineCount; line++)
            if (hidden.isHidden(line)) line,
        ],
        [
          for (var line = 1; line <= text.lineCount; line++)
            [
              model.getParentFoldLine(line),
              model.getPreviousFoldLine(line),
              model.getNextFoldLine(line),
            ],
        ],
      ]);
      log.clear();
    }
    hidden.dispose();
    model.dispose();
    results.add([log, text.getAllDecorations().length]);
    text.dispose();
    return results;
  }
}

class _Decorations(final ITextModel _text) implements IDecorationProvider {
  final Map<String, ModelDecorationOptions> _looks = {};

  @override
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  }) => _looks['$isCollapsed $isHidden $isManual'] ??= ModelDecorationOptions(
    description: '$isCollapsed $isHidden $isManual',
    stickiness: isCollapsed || isManual
        ? .alwaysGrowsWhenTypingAtEdges
        : .neverGrowsWhenTypingAtEdges,
  );

  @override
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => _text.changeDecorations(change);
}
