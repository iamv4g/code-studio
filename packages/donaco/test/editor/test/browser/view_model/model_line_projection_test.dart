import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/model_line_projection.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../common/test_text_model.dart';

VisibleLineProjection _createSplitLine(
  List<int> splitLengths,
  int wrappedTextIndentLength,
) {
  final breakOffsets = <int>[];
  for (final length in splitLengths) {
    breakOffsets.add((breakOffsets.lastOrNull ?? 0) + length);
  }
  return ModelLineProjection.create(
    ModelLineProjectionData(
      breakOffsets: breakOffsets,
      breakOffsetsVisibleColumn: [
        for (final offset in breakOffsets) offset.toDouble(),
      ],
      wrappedTextIndentLength: wrappedTextIndentLength,
    ),
  ) as VisibleLineProjection;
}

void main() {
  TextModel createModel(String text) {
    final model = createTextModel(text);
    addTearDown(model.dispose);
    return model;
  }

  group('Editor ViewModel - SplitLinesCollection', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('SplitLine', () {
      final model = createModel('My First LineMy Second LineAnd another one');
      void check(
        VisibleLineProjection line,
        List<String> contents,
        int indentLength,
      ) {
        expect(line.viewLineCount, 3);
        expect([
          for (var i = 0; i < 3; i++)
            line.getViewLineContent(model, 1, outputLineIndex: i),
        ], contents);
        expect(
          [
            for (var i = 0; i < 3; i++)
              line.getViewLineMaxColumn(model, 1, outputLineIndex: i),
          ],
          [for (final content in contents) content.length + 1],
        );
        expect([0, 1, 2].map(line.getViewLineContinuesWithWrappedLine), [
          true,
          true,
          false,
        ]);
        for (var column = 1; column <= 13; column++) {
          expect(
            line.getViewPositionOfModelPosition(0, column),
            Position(0, column),
          );
        }
        for (var column = 1 + 13; column <= 14 + 13; column++) {
          expect(
            line.getViewPositionOfModelPosition(0, column),
            Position(1, indentLength + column - 13),
          );
        }
        for (var column = 1 + 13 + 14; column <= 15 + 14 + 13; column++) {
          expect(
            line.getViewPositionOfModelPosition(0, column),
            Position(2, indentLength + column - 13 - 14),
          );
        }
      }

      final line1 = _createSplitLine([13, 14, 15], 0);
      check(line1, ['My First Line', 'My Second Line', 'And another one'], 0);
      for (var column = 1; column <= 14; column++) {
        expect(line1.getModelColumnOfViewPosition(0, column), column);
      }
      for (var column = 1; column <= 15; column++) {
        expect(line1.getModelColumnOfViewPosition(1, column), 13 + column);
      }
      for (var column = 1; column <= 16; column++) {
        expect(line1.getModelColumnOfViewPosition(2, column), 13 + 14 + column);
      }

      final line2 = _createSplitLine([13, 14, 15], 4);
      check(line2, [
        'My First Line',
        '    My Second Line',
        '    And another one',
      ], 4);
      expect(
        [
          for (var i = 0; i < 3; i++)
            [
              for (
                var column = 1;
                column <=
                    line2.getViewLineMaxColumn(model, 1, outputLineIndex: i);
                column++
              )
                line2.getModelColumnOfViewPosition(i, column),
            ],
        ],
        [
          [for (var column = 1; column <= 14; column++) column],
          [
            14,
            14,
            14,
            14,
            for (var column = 14; column <= 28; column++) column,
          ],
          [
            28,
            28,
            28,
            28,
            for (var column = 28; column <= 43; column++) column,
          ],
        ],
      );
    });
  });

  group('not in upstream', () {
    test('a line keeps how it is wrapped while it is hidden', () {
      final wrapped = _createSplitLine([1, 1], 0);
      final hidden = wrapped.copyWith(isVisible: false);
      expect(hidden, isA<HiddenLineProjection>());
      expect(hidden.isVisible, isFalse);
      expect(hidden.viewLineCount, 0);
      expect(hidden.projectionData, same(wrapped.projectionData));
      expect(hidden.copyWith(isVisible: false), same(hidden));
      final shown = hidden.copyWith(isVisible: true);
      expect(shown.isVisible, isTrue);
      expect(shown.viewLineCount, 2);
      expect(wrapped.copyWith(isVisible: true), same(wrapped));
    });

    test('all lines that are shown as they are share one object', () {
      final line = ModelLineProjection.create(null);
      final hidden = ModelLineProjection.create(null, isVisible: false);
      expect(line.projectionData, isNull);
      expect(ModelLineProjection.create(null), same(line));
      expect(line.copyWith(isVisible: false), same(hidden));
      expect(hidden.copyWith(isVisible: true), same(line));
    });

    test('a line that is shown as it is', () {
      final model = createModel('ab\n\tcde');
      final line = ModelLineProjection.create(null) as VisibleLineProjection;
      expect(line.viewLineCount, 1);
      expect(line.getViewLineContent(model, 2, outputLineIndex: 0), '\tcde');
      expect(line.getViewLineLength(model, 2, outputLineIndex: 0), 4);
      expect(line.getViewLineMinColumn(0), 1);
      expect(line.getViewLineMaxColumn(model, 2, outputLineIndex: 0), 5);
      expect(line.getViewLineContinuesWithWrappedLine(0), isFalse);
      expect(line.getModelColumnOfViewPosition(0, 3), 3);
      expect(line.getViewPositionOfModelPosition(7, 3), const Position(7, 3));
      expect(line.getViewLineNumberOfModelPosition(7, 3), 7);
      expect(
        line.normalizePosition(0, const Position(7, 3), .left),
        const Position(7, 3),
      );
      expect(line.getInjectedTextAt(0, 3), isNull);

      final ViewLineData(
        :content,
        :continuesWithWrappedLine,
        :minColumn,
        :maxColumn,
        :startVisibleColumn,
        :tokens,
        :inlineDecorations,
      ) = line
          .getViewLinesData(
            model,
            2,
            outputLineIndex: 0,
            count: 1,
            baseViewLineNumber: 7,
          )
          .single;
      expect(content, '\tcde');
      expect(continuesWithWrappedLine, isFalse);
      expect((minColumn, maxColumn, startVisibleColumn), (1, 5, 0));
      expect(tokens, isA<LineTokens>());
      expect(inlineDecorations, isEmpty);
    });

    test('a wrapped line with injected text', () {
      final model = createModel('x\nabcdef');
      const options = InjectedTextOptions(content: 'IN', inlineClassName: 'i');
      final line = ModelLineProjection.create(
        const ModelLineProjectionData(
          injections: [LineInjection(2, options)],
          breakOffsets: [3, 6, 8],
          breakOffsetsVisibleColumn: [3, 6, 8],
          wrappedTextIndentLength: 1,
        ),
      ) as VisibleLineProjection;
      expect(
        [
          for (var i = 0; i < 3; i++)
            line.getViewLineContent(model, 2, outputLineIndex: i),
        ],
        ['abI', ' Ncd', ' ef'],
      );
      expect([0, 1, 2].map(line.getViewLineMinColumn), [1, 2, 2]);
      expect(line.getViewLineLength(model, 2, outputLineIndex: 1), 4);
      expect(line.getInjectedTextAt(0, 3), same(options));
      expect(line.getInjectedTextAt(2, 3), isNull);
      expect(line.getViewLineNumberOfModelPosition(5, 5), 7);
      expect(
        line.getViewPositionOfModelPosition(5, 3, .right),
        const Position(6, 3),
      );
      expect(
        line.normalizePosition(1, const Position(6, 2), .left),
        const Position(5, 3),
      );

      final [second, third] = line.getViewLinesData(
        model,
        2,
        outputLineIndex: 1,
        count: 2,
        baseViewLineNumber: 5,
      );
      expect(second.content, ' Ncd');
      expect(second.tokens.lineContent, 'Ncd');
      expect(second.continuesWithWrappedLine, isTrue);
      expect(
        (second.minColumn, second.maxColumn, second.startVisibleColumn),
        (2, 5, 3),
      );
      expect(second.inlineDecorations, const [
        InlineDecoration(Range(6, 2, 6, 3), 'i', .regular),
      ]);
      expect(third.content, ' ef');
      expect(third.continuesWithWrappedLine, isFalse);
      expect(third.startVisibleColumn, 6);
      expect(third.inlineDecorations, isEmpty);
      // The injected text has a token of its own.
      expect(
        [
          for (var i = 0; i < second.tokens.count; i++)
            second.tokens.getEndOffset(i),
        ],
        [2, 4],
      );
    });
  });
}
