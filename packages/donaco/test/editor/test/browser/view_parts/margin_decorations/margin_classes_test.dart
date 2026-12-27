import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

/// The scenario `marginDecorations` compares both functions with upstream.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  ModelDeltaDecoration decoration(
    int first,
    int last, {
    String? margin,
    String? lines,
    String? firstLine,
  }) => ModelDeltaDecoration(
    range: Range(first, 1, last, 1),
    options: ModelDecorationOptions(
      description: 'test',
      marginClassName: margin,
      linesDecorationsClassName: lines,
      firstLineDecorationClassName: firstLine,
    ),
  );

  /// The lines that were in view.
  late List<int> inView;

  /// What [decorations] have over the margin and beside the numbers.
  (LineClasses margin, LineClasses lines) find(
    List<String> text,
    List<ModelDeltaDecoration> decorations, {
    EditorOptions? options,
    double scrollTop = 0,
  }) {
    late (LineClasses, LineClasses) result;
    testViewModel(text, options ?? EditorOptions(), (viewModel, model, _) {
      model.deltaDecorations([], decorations);
      final layout = viewModel.viewLayout
        ..setScrollPosition(.immediate, scrollTop: scrollTop);
      final viewport = ViewportData(
        selections: const [],
        lines: layout.getLinesViewportData(),
        whitespaces: layout.getWhitespaceViewportData(),
        viewModel: viewModel,
      );
      inView = [
        for (var i = viewport.startLineNumber; i <= viewport.endLineNumber; i++)
          i,
      ];
      result = (
        viewport.findMarginClasses(),
        viewport.findLineDecorationClasses(),
      );
    });
    return result;
  }

  test('without a decoration no line has a class', () {
    final (margin, lines) = find(['a', 'b'], [decoration(1, 2)]);
    expect(margin, isEmpty);
    expect(lines, isEmpty);
  });

  test('a decoration has its classes in all of its lines', () {
    final (margin, lines) = find(
      ['a', 'b', 'c'],
      [decoration(1, 2, margin: 'strip', lines: 'sign', firstLine: 'arrow')],
    );
    expect(margin, {
      1: ['strip'],
      2: ['strip'],
    });
    expect(lines, {
      1: ['arrow', 'sign'],
      2: ['sign'],
    });
  });

  test('a class is once in a line, and the classes are in order', () {
    final (margin, lines) = find(
      ['a', 'b', 'c', 'd'],
      [
        decoration(3, 4, margin: 'b'),
        decoration(1, 3, margin: 'b'),
        decoration(2, 2, margin: 'a'),
        decoration(2, 3, lines: 'same', firstLine: 'same'),
      ],
    );
    expect(margin, {
      1: ['b'],
      2: ['a', 'b'],
      3: ['b'],
      4: ['b'],
    });
    expect(lines, {
      2: ['same'],
      3: ['same'],
    });
  });

  test('a wrapped line has the arrow only in its first row', () {
    final (_, lines) = find(
      ['a', 'abcdefgh'],
      [decoration(2, 2, lines: 'sign', firstLine: 'arrow')],
      options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
    );
    expect(lines, {
      2: ['arrow', 'sign'],
    });
    final (margin, _) = find(
      ['a', 'abcdefgh'],
      [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 9),
          options: ModelDecorationOptions(
            description: 'test',
            marginClassName: 'strip',
          ),
        ),
      ],
      options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
    );
    expect(margin.keys, [2, 3]);
  });

  test('only the lines in view are there', () {
    final (margin, lines) = find(List.filled(1000, 'a'), [
      decoration(1, 1000, margin: 'strip', firstLine: 'arrow'),
      decoration(1, 1, margin: 'above'),
    ], scrollTop: 5000);
    expect(inView.first, greaterThan(100));
    expect(inView.last, lessThan(1000));
    expect(margin.keys, inView);
    expect(margin.values, everyElement(['strip']));
    expect(lines, isEmpty);
  });
}
