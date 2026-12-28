import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

/// The scenario `indentGuides` compares the guides of each line with upstream.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  /// The guides of the lines from [from] on, each by a letter and its column: `i` for
  /// one of the indentation and `b` for one of brackets, large if it is active.
  /// Behind one along a line comes the column where it ends.
  List<String> read(
    String text,
    EditorGuidesOptions options, {
    Position cursor = const Position(1, 1),
    int from = 1,
    int? to,
  }) {
    String describe(IndentGuide guide) {
      final IndentGuide(
        :isOfBrackets,
        :isActive,
        :visibleColumn,
        :column,
        :horizontalLine,
      ) = guide;
      final letter = isOfBrackets ? 'b' : 'i';
      return [
        if (isActive) letter.toUpperCase() else letter,
        visibleColumn ?? 'c$column',
        if (horizontalLine case IndentGuideHorizontalLine(
          :final top,
          :final endColumn,
        ))
          '${top ? '^' : '_'}$endColumn',
      ].join();
    }

    late List<String> result;
    testViewModel(text.split('\n'), EditorOptions(), (viewModel, _, _) {
      result = [
        for (final guides in viewModel.getGuides(
          from,
          to ?? viewModel.lineCount,
          cursor: cursor,
          options: options,
        ))
          guides.map(describe).join(' '),
      ];
    });
    return result;
  }

  group('the guides of the indentation', () {
    const text = 'a\n    b\n        c\n        d\n    e';

    test('are one for each level, with that of the cursor', () {
      const options = EditorGuidesOptions();
      // Before a block it is the one of that, too.
      expect(read(text, options), ['', 'I1', 'I1 i5', 'I1 i5', 'I1']);
      expect(read(text, options, cursor: const Position(4, 1)), [
        '',
        'i1',
        'i1 I5',
        'i1 I5',
        'i1',
      ]);
      // The cursor may be out of these lines. Below a block it is the one of that.
      expect(
        read(text, options, cursor: const Position(5, 1), from: 3, to: 4),
        ['i1 I5', 'i1 I5'],
      );
    });

    test('have none that is active with off', () {
      expect(
        read(
          text,
          const EditorGuidesOptions(highlightActiveIndentation: .off),
          cursor: const Position(4, 1),
        ),
        ['', 'i1', 'i1 i5', 'i1 i5', 'i1'],
      );
    });

    test('are none without the option', () {
      expect(
        read(
          text,
          const EditorGuidesOptions(indentation: false),
          cursor: const Position(4, 1),
        ),
        ['', '', '', '', ''],
      );
    });

    test('go through injected text that is wrapped behind the last line', () {
      final options = EditorOptions(
        wordWrap: .wordWrapColumn,
        wordWrapColumn: 10,
      );
      testViewModel(['    a', '    b', '    c'], options, (
        viewModel,
        model,
        _,
      ) {
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(2, 6, 2, 6),
            options: ModelDecorationOptions(
              description: 'test',
              after: const InjectedTextOptions(content: ' word word'),
              showIfCollapsed: true,
            ),
          ),
        ]);
        expect(viewModel.lineCount, greaterThan(4));
        final to = viewModel.lineCount - 1;
        final guides = viewModel.getGuides(
          1,
          to,
          cursor: const Position(1, 1),
          options: const EditorGuidesOptions(),
        );
        expect(
          [for (final it in guides) it.single.isActive],
          [for (var line = 1; line <= to; line++) true],
        );
      });
    });

    test('are followed as far as the line behind the last one', () {
      testViewModel(List.filled(9, '    a'), EditorOptions(), (
        viewModel,
        _,
        _,
      ) {
        ActiveIndentGuideInfo? find(int to) => viewModel.findActiveIndentGuide(
          2,
          to,
          cursor: const Position(3, 1),
          options: const EditorGuidesOptions(),
        );
        expect(find(5)?.endLineNumber, 6);
        expect(find(9)?.endLineNumber, 9);
      });
    });

    test('know their level', () {
      testViewModel(['            a'], EditorOptions(), (viewModel, _, _) {
        final guides = viewModel.getGuides(
          1,
          1,
          cursor: const Position(1, 1),
          options: const EditorGuidesOptions(),
        );
        expect([for (final it in guides.single) it.level], [0, 1, 2]);
      });
    });
  });

  group('the guides of brackets', () {
    const text = '{\n        (\n            a\n        )\n}';

    test('take the place of those of the indentation', () {
      expect(read(text, const EditorGuidesOptions(bracketPairs: .all)), [
        '',
        'b1 i5',
        'b1 i5 b9',
        'b1 i5',
        '',
      ]);
      expect(
        read(
          text,
          const EditorGuidesOptions(bracketPairs: .all, indentation: false),
        ),
        ['', 'b1', 'b1 b9', 'b1', ''],
      );
    });

    test('leave no active guide of the indentation beside them', () {
      const cursor = Position(3, 13);
      expect(
        read(
          text,
          const EditorGuidesOptions(bracketPairs: .active),
          cursor: cursor,
        ),
        ['', 'i1 i5', 'i1 i5 B9', 'i1 i5', ''],
      );
      expect(
        read(
          '{\n        a\n}',
          const EditorGuidesOptions(
            bracketPairs: .all,
            highlightActiveBracketPair: false,
          ),
          cursor: const Position(2, 9),
        ),
        ['', 'b1 i5', ''],
      );
      expect(
        read(
          '{\n        a\n}',
          const EditorGuidesOptions(
            bracketPairs: .all,
            highlightActiveIndentation: .always,
          ),
          cursor: const Position(2, 9),
        ),
        ['', 'B1 I5', ''],
      );
    });

    test('of a pair within one line come first', () {
      expect(
        read(
          '    (a)',
          const EditorGuidesOptions(
            bracketPairs: .all,
            bracketPairsHorizontal: .all,
          ),
        ),
        ['bc6_7 i1'],
      );
    });

    test('go along the line for the pairs that are wanted', () {
      const text = '    a (\n        b {\n    c }\n    )';
      for (final (horizontal, expected) in const [
        (BracketPairGuides.none, ['i1', 'i1 B5', 'i1 B5 b5', 'i1']),
        (BracketPairGuides.active, ['i1 B5_7', 'i1 B5', 'i1 B5 b5', 'i1']),
        (
          BracketPairGuides.all,
          ['i1 B5_7', 'i1 B5 b5_11', 'i1 B5 b5 b5_7', 'i1'],
        ),
      ]) {
        expect(
          read(
            text,
            EditorGuidesOptions(
              bracketPairs: .all,
              bracketPairsHorizontal: horizontal,
            ),
            cursor: const Position(1, 8),
          ),
          expected,
          reason: horizontal.name,
        );
      }
    });
  });
}
