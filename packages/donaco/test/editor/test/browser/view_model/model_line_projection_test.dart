// Upstream: src/vs/editor/test/browser/viewModel/modelLineProjection.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/model_line_projection.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_lines.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../common/test_font_info.dart';
import '../../common/test_text_model.dart';
import '../../common/test_tokenization_support.dart';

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

/// The lines of a view that shows [model], with the usual options.
ViewModelLinesFromProjectedModel _createLines(
  TextModel model, {
  int wrappingColumn = -1,
  WrappingIndent wrappingIndent = .same,
}) {
  final factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );
  return ViewModelLinesFromProjectedModel(
    editorId: 1,
    model: model,
    advancedLineBreaksComputerFactory: factory,
    simpleLineBreaksComputerFactory: factory,
    tabSize: model.options.tabSize,
    wrapping: WrappingSettings(
      fontInfo: createTestFontInfo(),
      wrappingStrategy: .simple,
      wrappingColumn: wrappingColumn,
      wrappingIndent: wrappingIndent,
      wordBreak: .normal,
      wrapOnEscapedLineFeeds: false,
      useTwoCellFullwidthCharacters: false,
    ),
  );
}

/// A line of the view. Each of its tokens has its end and its color.
typedef _Line = ({
  String content,
  int minColumn,
  int maxColumn,
  List<(int, int)> tokens,
});

/// [line] as a list, which `expect` compares with all that is in it.
List<Object>? _toList(_Line? line) => line == null
    ? null
    : [line.content, line.minColumn, line.maxColumn, line.tokens];

_Line? _describe(ViewLineData? line) => line == null
    ? null
    : (
        content: line.content,
        minColumn: line.minColumn,
        maxColumn: line.maxColumn,
        tokens: [
          for (var i = 0; i < line.tokens.count; i++)
            (line.tokens.getEndOffset(i), line.tokens.getForeground(i).value),
        ],
      );

const _kText = [
  'class Nice {',
  '\tfunction hi() {',
  '\t\tconsole.log("Hello world");',
  '\t}',
  '\tfunction hello() {',
  '\t\tconsole.log("Hello world, this is a somewhat longer line");',
  '\t}',
  '}',
];

/// The start and the color of each token of a line.
const _kTokens = [
  [(0, 1), (5, 2), (6, 3), (10, 4)],
  [(0, 5), (1, 6), (9, 7), (10, 8), (12, 9)],
  [(0, 10), (2, 11), (9, 12), (10, 13), (13, 14), (14, 15), (27, 16)],
  [(0, 17)],
  [(0, 18), (1, 19), (9, 20), (10, 21), (15, 22)],
  [(0, 23), (2, 24), (9, 25), (10, 26), (13, 27), (14, 28), (59, 29)],
  [(0, 30)],
  [(0, 31)],
];

const _kNotWrapped = <_Line>[
  (
    content: 'class Nice {',
    minColumn: 1,
    maxColumn: 13,
    tokens: [(5, 1), (6, 2), (10, 3), (12, 4)],
  ),
  (
    content: '\tfunction hi() {',
    minColumn: 1,
    maxColumn: 17,
    tokens: [(1, 5), (9, 6), (10, 7), (12, 8), (16, 9)],
  ),
  (
    content: '\t\tconsole.log("Hello world");',
    minColumn: 1,
    maxColumn: 30,
    tokens: [
      (2, 10),
      (9, 11),
      (10, 12),
      (13, 13),
      (14, 14),
      (27, 15),
      (29, 16),
    ],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 17)]),
  (
    content: '\tfunction hello() {',
    minColumn: 1,
    maxColumn: 20,
    tokens: [(1, 18), (9, 19), (10, 20), (15, 21), (19, 22)],
  ),
  (
    content: '\t\tconsole.log("Hello world, this is a somewhat longer line");',
    minColumn: 1,
    maxColumn: 62,
    tokens: [
      (2, 23),
      (9, 24),
      (10, 25),
      (13, 26),
      (14, 27),
      (59, 28),
      (61, 29),
    ],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 30)]),
  (content: '}', minColumn: 1, maxColumn: 2, tokens: [(1, 31)]),
];

const _kWrapped = <_Line>[
  (
    content: 'class Nice {',
    minColumn: 1,
    maxColumn: 13,
    tokens: [(5, 1), (6, 2), (10, 3), (12, 4)],
  ),
  (
    content: '\tfunction hi() {',
    minColumn: 1,
    maxColumn: 17,
    tokens: [(1, 5), (9, 6), (10, 7), (12, 8), (16, 9)],
  ),
  (
    content: '\t\tconsole.log("Hello ',
    minColumn: 1,
    maxColumn: 22,
    tokens: [(2, 10), (9, 11), (10, 12), (13, 13), (14, 14), (21, 15)],
  ),
  (
    content: '            world");',
    minColumn: 13,
    maxColumn: 21,
    tokens: [(18, 15), (20, 16)],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 17)]),
  (
    content: '\tfunction hello() {',
    minColumn: 1,
    maxColumn: 20,
    tokens: [(1, 18), (9, 19), (10, 20), (15, 21), (19, 22)],
  ),
  (
    content: '\t\tconsole.log("Hello ',
    minColumn: 1,
    maxColumn: 22,
    tokens: [(2, 23), (9, 24), (10, 25), (13, 26), (14, 27), (21, 28)],
  ),
  (
    content: '            world, this is a ',
    minColumn: 13,
    maxColumn: 30,
    tokens: [(29, 28)],
  ),
  (
    content: '            somewhat longer ',
    minColumn: 13,
    maxColumn: 29,
    tokens: [(28, 28)],
  ),
  (
    content: '            line");',
    minColumn: 13,
    maxColumn: 20,
    tokens: [(17, 28), (19, 29)],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 30)]),
  (content: '}', minColumn: 1, maxColumn: 2, tokens: [(1, 31)]),
];

const _kWrappedWithInjectedText = <_Line>[
  (
    content: 'class Nivery very long ',
    minColumn: 1,
    maxColumn: 24,
    tokens: [(5, 1), (6, 2), (8, 3), (23, 1)],
  ),
  (
    content: '    injected text that causes ',
    minColumn: 5,
    maxColumn: 31,
    tokens: [(30, 1)],
  ),
  (
    content: '    a line breakce {',
    minColumn: 5,
    maxColumn: 21,
    tokens: [(16, 1), (18, 3), (20, 4)],
  ),
  (
    content: '\tfunction hi() {',
    minColumn: 1,
    maxColumn: 17,
    tokens: [(1, 5), (9, 6), (10, 7), (12, 8), (16, 9)],
  ),
  (
    content: '\t\tconsole.log("Hello ',
    minColumn: 1,
    maxColumn: 22,
    tokens: [(2, 10), (9, 11), (10, 12), (13, 13), (14, 14), (21, 15)],
  ),
  (
    content: '            world");',
    minColumn: 13,
    maxColumn: 21,
    tokens: [(18, 15), (20, 16)],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 17)]),
  (
    content: '\tfunction hello() {',
    minColumn: 1,
    maxColumn: 20,
    tokens: [(1, 18), (9, 19), (10, 20), (15, 21), (19, 22)],
  ),
  (
    content: '\t\tconsole.log("Hello ',
    minColumn: 1,
    maxColumn: 22,
    tokens: [(2, 23), (9, 24), (10, 25), (13, 26), (14, 27), (21, 28)],
  ),
  (
    content: '            world, this is a ',
    minColumn: 13,
    maxColumn: 30,
    tokens: [(29, 28)],
  ),
  (
    content: '            somewhat longer ',
    minColumn: 13,
    maxColumn: 29,
    tokens: [(28, 28)],
  ),
  (
    content: '            line");',
    minColumn: 13,
    maxColumn: 20,
    tokens: [(17, 28), (19, 29)],
  ),
  (content: '\t}', minColumn: 1, maxColumn: 3, tokens: [(2, 30)]),
  (content: '}', minColumn: 1, maxColumn: 2, tokens: [(1, 31)]),
];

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
    test('Invalid line numbers', () {
      final lines = _createLines(
        createModel(
          'int main() {\n\tprintf("Hello world!");\n}\n'
          'int main() {\n\tprintf("Hello world!");\n}',
        ),
      );
      addTearDown(lines.dispose);
      expect(lines.viewLineCount, 6);

      List<T> ask<T>(int from, int to, T Function(int line) question) => [
        for (var line = from; line <= to; line++) question(line),
      ];

      expect(
        ask(-1, 7, (line) => lines.getViewLinesIndentGuides(line, line).single),
        [0, 0, 0, 1, 0, 0, 1, 0, 0],
      );
      expect(lines.getViewLinesIndentGuides(0, 7), [0, 1, 0, 0, 1, 0]);
      const first = 'int main() {';
      const second = '\tprintf("Hello world!");';
      expect(ask(-1, 7, lines.getViewLineContent), [
        ...[first, first, first, second, '}'],
        ...[first, second, '}', '}'],
      ]);
      expect(ask(-1, 7, lines.getViewLineMinColumn), List.filled(9, 1));
      expect(ask(-1, 7, lines.getViewLineMaxColumn), [
        13,
        13,
        13,
        25,
        2,
        13,
        25,
        2,
        2,
      ]);
      expect(
        ask(
          -1,
          8,
          (line) => lines.convertViewPositionToModelPosition(Position(line, 1)),
        ),
        [
          for (final line in [1, 1, 1, 2, 3, 4, 5, 6, 6, 6]) Position(line, 1),
        ],
      );
    });

    test('issue #3662', () {
      final model = createModel(
        'int main() {\n\tprintf("Hello world!");\n}\n'
        'int main() {\n\tprintf("Hello world!");\n}',
      );
      final lines = _createLines(model);
      addTearDown(lines.dispose);
      lines.setHiddenAreas(const [Range(1, 1, 3, 1), Range(5, 1, 6, 1)]);
      expect(lines.viewLineCount, 1);

      for (var line = 0; line <= model.lineCount + 1; line++) {
        final isValid = line >= 1 && line <= model.lineCount;
        final minColumn = isValid ? model.getLineMinColumn(line) : 1;
        final maxColumn = isValid ? model.getLineMaxColumn(line) : 1;
        for (var column = minColumn - 1; column <= maxColumn + 1; column++) {
          final position = lines.convertModelPositionToViewPosition(
            Position(line, column),
          );
          expect(position.lineNumber, 1);
          expect(
            position.column,
            inInclusiveRange(
              lines.getViewLineMinColumn(1),
              lines.getViewLineMaxColumn(1),
            ),
            reason: 'model->view for $line, $column',
          );
        }
      }
      for (var line = 0; line <= 2; line++) {
        final maxColumn = lines.getViewLineMaxColumn(line);
        for (
          var column = lines.getViewLineMinColumn(line) - 1;
          column <= maxColumn + 1;
          column++
        ) {
          final position = lines.convertViewPositionToModelPosition(
            Position(line, column),
          );
          expect(
            position,
            model.validatePosition(position),
            reason: 'view->model for $line, $column',
          );
        }
      }
    });
  });

  group('SplitLinesCollection', () {
    late TextModel model;

    setUp(() {
      var lineIndex = 0;
      final registration = tokenizationRegistry.register(
        'modelModeTest1',
        TestTokenizationSupport(
          (line, state) => (
            tokens: [
              for (final (start, color) in _kTokens[lineIndex++]) ...[
                start,
                color << kForegroundOffset,
              ],
            ],
            endState: state,
          ),
        ),
      );
      model = createTextModel(_kText.join('\n'), languageId: 'modelModeTest1');
      // force tokenization
      model.tokenization.forceTokenization(model.lineCount);
      addTearDown(() {
        model.dispose();
        registration.dispose();
      });
    });

    ensureNoDisposablesAreLeakedInTestSuite();

    void checkLines(ViewModelLinesFromProjectedModel lines, List<_Line> all) {
      for (final (index, line) in all.indexed) {
        expect(lines.getViewLineContent(index + 1), line.content);
        expect(
          _toList(_describe(lines.getViewLineData(index + 1))),
          _toList(line),
        );
      }
      for (var start = 0; start < all.length; start++) {
        for (var end = start + 1; end <= all.length; end++) {
          // All of them, and some with holes
          for (final modulo in [1, 2, 3]) {
            final needed = [for (var i = start; i < end; i++) i % modulo == 0];
            expect(
              [
                for (final line in lines.getViewLinesData(
                  start + 1,
                  end,
                  needed,
                ))
                  _toList(_describe(line)),
              ],
              [
                for (var i = start; i < end; i++)
                  needed[i - start] ? _toList(all[i]) : null,
              ],
            );
          }
        }
      }
    }

    List<bool> getVisible(ViewModelLinesFromProjectedModel lines) => [
      for (var line = 1; line <= model.lineCount; line++)
        lines.modelPositionIsVisible(Position(line, 1)),
    ];

    test('getViewLinesData - no wrapping', () {
      final lines = _createLines(model, wrappingIndent: .indent);
      expect(lines.viewLineCount, 8);
      expect(getVisible(lines), List.filled(8, true));
      checkLines(lines, _kNotWrapped);

      lines.setHiddenAreas(const [Range(2, 1, 4, 1)]);
      expect(lines.viewLineCount, 5);
      expect(getVisible(lines), [
        true,
        false,
        false,
        false,
        true,
        true,
        true,
        true,
      ]);
      checkLines(lines, [_kNotWrapped.first, ..._kNotWrapped.skip(4)]);
    });

    test('getViewLinesData - with wrapping', () {
      final lines = _createLines(
        model,
        wrappingColumn: 30,
        wrappingIndent: .indent,
      );
      expect(lines.viewLineCount, 12);
      expect(getVisible(lines), List.filled(8, true));
      checkLines(lines, _kWrapped);

      lines.setHiddenAreas(const [Range(2, 1, 4, 1)]);
      expect(lines.viewLineCount, 8);
      expect(getVisible(lines), [
        true,
        false,
        false,
        false,
        true,
        true,
        true,
        true,
      ]);
      checkLines(lines, [_kWrapped.first, ..._kWrapped.skip(5)]);
    });

    test('getViewLinesData - with wrapping and injected text', () {
      model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 9, 1, 9),
          options: ModelDecorationOptions(
            description: 'example',
            after: const InjectedTextOptions(
              content: 'very very long injected text that causes a line break',
              inlineClassName: 'myClassName',
            ),
            showIfCollapsed: true,
          ),
        ),
      ]);
      final lines = _createLines(
        model,
        wrappingColumn: 30,
        wrappingIndent: .indent,
      );
      expect(lines.viewLineCount, 14);
      expect(lines.getViewLineMaxColumn(1), 24);
      checkLines(lines, _kWrappedWithInjectedText);

      expect(
        [
          for (final line in lines.getViewLinesData(
            1,
            14,
            List.filled(14, true),
          ))
            [
              for (final decoration in line!.inlineDecorations)
                (
                  decoration.range.startColumn - 1,
                  decoration.range.endColumn - 1,
                ),
            ],
        ],
        [
          [(8, 23)],
          [(4, 30)],
          [(4, 16)],
          for (var i = 0; i < 11; i++) <(int, int)>[],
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

    test('a wrapped line is indented from its second line on', () {
      final model = createTextModel('abcd');
      addTearDown(model.dispose);
      for (final length in [0, 1, 64, 65, 66, 200]) {
        final line = ModelLineProjection.create(
          ModelLineProjectionData(
            breakOffsets: const [2, 4],
            breakOffsetsVisibleColumn: const [2, 4],
            wrappedTextIndentLength: length,
          ),
        ) as VisibleLineProjection;
        expect(
          [
            for (var i = 0; i < 2; i++)
              line.getViewLineContent(model, 1, outputLineIndex: i),
          ],
          ['ab', '${' ' * length}cd'],
        );
      }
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
