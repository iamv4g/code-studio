// Upstream: src/vs/editor/test/browser/controller/mouseTarget.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/mouse_target.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:test/test.dart';

import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../view_model/test_view_model.dart';

/// Every view column, injected text included, is 10px wide.
class _Text(
  final ViewModel _viewModel,
  final EditorLayoutInfo layoutInfo, {

  /// Where each line begins.
  final double _left = 0,

  /// Whether nothing of the lines is on the screen.
  final bool _isEmpty = false,
}) implements IPaintedText {
  @override
  List<PaintedCursor> cursors = const [];

  @override
  ({double left, double right})? getExtentOfLine(int lineNumber) => _isEmpty
      ? null
      : (
          left: _left,
          right: _left + (_viewModel.getLineMaxColumn(lineNumber) - 1) * 10,
        );

  @override
  int? getLeftOf(Position position) =>
      _isEmpty ? null : _left.round() + (position.column - 1) * 10;

  /// How often a column was asked for.
  int columnCount = 0;

  @override
  int? getColumnAt(int lineNumber, double left) {
    columnCount++;
    return _isEmpty ? null : ((left - _left) / 10).round() + 1;
  }
}

/// Finds targets at places counted from the start of the text.
typedef _Find = MouseTarget Function(double left, [double y]);

void _withText(
  List<String> lines,
  void Function(_Find find, _Text text, ViewModel viewModel, TextModel model)
  body, {
  EditorOptions? options,
  double left = 0,
  bool isEmpty = false,
}) => testViewModel(lines, options ?? EditorOptions(), (
  viewModel,
  model,
  configuration,
) {
  final layoutInfo = configuration.options.get(.layoutInfo);
  final text = _Text(viewModel, layoutInfo, left: left, isEmpty: isEmpty);
  final finder = MouseTargetFinder(
    ViewContext(configuration, TestColorTheme(), viewModel),
    text,
  );
  body(
    (left, [y = 5]) => finder.find(layoutInfo.contentLeft + left, y),
    text,
    viewModel,
    model,
  );
});

void main() {
  group('MouseTargetFactory', () {
    test(
      'a renderer hit test on injected text reports it, like the DOM hit test',
      () {
        _withText(['let y = 1;'], (find, _, _, model) {
          _inject(model, const Position(1, 6), ': number');

          Object? hitTest(double offset) => switch (find(offset)) {
            TextTarget(:final position, :final injectedText) => (
              position,
              injectedText?.content,
            ),
            _ => null,
          };

          // The view line is `let y: number = 1;`, and `: number` is view
          // columns 6 to 14
          expect(
            [hitTest(22), hitTest(98), hitTest(152)],
            [
              (const Position(1, 3), null),
              (const Position(1, 6), ': number'),
              (const Position(1, 16), null),
            ],
          );
        });
      },
    );
  });

  test('a character counts from its middle for the next place', () {
    _withText(['abc'], (find, _, _, _) {
      expect(find(14).position, const Position(1, 2));
      expect(find(14).range, const Range(1, 2, 1, 3));
      expect(find(16).position, const Position(1, 3));
      expect(find(16).range, const Range(1, 2, 1, 3));
      // On the place itself there is no character that is meant.
      expect(find(10.5).range, const Range(1, 2, 1, 2));
    });
  });

  test('beside the text it tells how far that is away', () {
    _withText(['abc', ''], (find, _, _, _) {
      expect(find(34), _isEmpty(const Position(1, 4), distance: 4));
      expect(find(34).mouseColumn, 4);
      expect(find(300).mouseColumn, 31);
      expect(find(12, 25), _isEmpty(const Position(2, 1), distance: 12));
    });
  });

  test('beside the text no character is looked for', () {
    _withText(['abc', ''], left: 50, (find, text, _, _) {
      for (final (left, y) in [
        (30.0, 5.0),
        (80.0, 5.0),
        (300.0, 5.0),
        (50.0, 25.0),
      ]) {
        expect(find(left, y), isA<EmptyTarget>());
      }
      expect(text.columnCount, 0);
      find(60);
      expect(text.columnCount, 1);
    });
  });

  test('a line from right to left begins on its right side', () {
    _withText(['אבג'], left: 50, (find, _, _, model) {
      model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      // Upstream takes the text itself for empty when it is further from the left
      // than it is wide, and tells a distance that is not one.
      expect(find(30), _isEmpty(const Position(1, 4), distance: 20));
      expect(find(62), isA<TextTarget>());
      expect(find(80), _isEmpty(const Position(1, 1), distance: 0));
      expect(find(85), _isEmpty(const Position(1, 1), distance: 5));
      // Between the numbers of the lines and the text
      expect(find(-1).position, const Position(1, 4));
    });
  });

  test('the lanes of the glyph margin are those of the line in the text', () {
    _withText(
      ['abcdefgh', 'x'],
      options: EditorOptions(
        glyphMargin: true,
        wordWrap: .wordWrapColumn,
        wordWrapColumn: 4,
      ),
      (find, text, viewModel, _) {
        viewModel.glyphLanes
          ..reset(2)
          ..push(.left, const Range(1, 1, 1, 1))
          ..push(.right, const Range(2, 1, 2, 1));
        final left = -text.layoutInfo.contentLeft;
        GlyphMarginLane? laneAt(int viewLine) {
          final top = viewModel.viewLayout.getVerticalOffsetForLineNumber(
            viewLine,
          );
          return (find(left + 1.0, top + 5.0) as MarginTarget).lane;
        }

        // The second line in view belongs to the first one of the text.
        expect(
          [for (var i = 1; i <= 3; i++) laneAt(i)],
          const <GlyphMarginLane>[.left, .left, .right],
        );
      },
    );
  });

  test('the margin begins behind a minimap on the left', () {
    _withText(
      ['abc'],
      options: EditorOptions(
        glyphMargin: true,
        minimap: const EditorMinimapOptions(side: .left),
      ),
      (find, text, _, _) {
        final EditorLayoutInfo(
          :contentLeft,
          :glyphMarginLeft,
          :lineNumbersLeft,
        ) = text.layoutInfo;
        expect(glyphMarginLeft, greaterThan(0));
        MouseTarget at(int x) => find((x - contentLeft).toDouble());
        expect(at(glyphMarginLeft - 1), isNot(isA<MarginTarget>()));
        for (final (x, part) in [
          (glyphMarginLeft, MarginPart.glyphMargin),
          (lineNumbersLeft - 1, MarginPart.glyphMargin),
          (lineNumbersLeft + 1, MarginPart.lineNumbers),
        ]) {
          expect(
            at(x),
            isA<MarginTarget>().having((it) => it.part, 'part', part),
          );
        }
      },
    );
  });

  test('the row of pixels below the text is of its last line, but not below a '
      'zone', () {
    _withText(['abc', 'def'], (find, _, viewModel, _) {
      final bottom = viewModel.viewLayout
          .getVerticalOffsetAfterLineNumber(2)
          .toDouble();
      expect(find(12, bottom), isA<TextTarget>());
      expect(find(12, bottom).position, const Position(2, 2));
      Matcher isBelow() => isA<EmptyTarget>()
          .having((it) => it.position, 'position', const Position(2, 4))
          .having((it) => it.isOutsideLines, 'isOutsideLines', isTrue);
      expect(find(12, bottom + 1), isBelow());
      viewModel.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(2, ordinal: 0, height: 30, minWidth: 0),
      );
      expect(find(12, bottom), isA<ViewZoneTarget>());
      expect(find(12, bottom + 29), isA<ViewZoneTarget>());
      expect(find(12, bottom + 30), isBelow());
      expect(find(12, bottom + 31), isBelow());
    });
  });

  test('above the edge is what stands at the edge', () {
    _withText(['abc'], (find, _, viewModel, _) {
      expect(find(12, -5).position, const Position(1, 2));
      viewModel.changeWhitespace(
        (accessor) =>
            accessor.insertWhitespace(0, ordinal: 0, height: 30, minWidth: 0),
      );
      expect(find(12, -5), isA<ViewZoneTarget>());
    });
  });

  group('the place at the edge that is nearest to one outside', () {
    /// Runs [body] with 40 lines of which the first in view is the eleventh, and
    /// the fourteenth is from right to left.
    void withLines(
      void Function(
        OutsideTarget? Function(double x, double y, [Position start]) find,
        EditorLayoutInfo layoutInfo,
        ViewModel viewModel,
      )
      body, {
      EditorOptions? options,
    }) => testViewModel(
      [for (var i = 1; i <= 40; i++) 'x' * i],
      options ?? EditorOptions(),
      (viewModel, model, configuration) {
        configuration.environment = const EditorEnvironment(
          width: 600,
          height: 200,
        );
        model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(14, 1, 14, 1),
            options: ModelDecorationOptions(
              description: 'test',
              textDirection: .rtl,
            ),
          ),
        ]);
        viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: viewModel.viewLayout
              .getVerticalOffsetForLineNumber(11)
              .toDouble(),
        );
        final layoutInfo = configuration.options.get(.layoutInfo);
        final finder = MouseTargetFinder(
          ViewContext(configuration, TestColorTheme(), viewModel),
          _Text(viewModel, layoutInfo),
        );
        body(
          (x, y, [start = const Position(1, 1)]) =>
              finder.findOutside(x, y, start),
          layoutInfo,
          viewModel,
        );
      },
    );

    Matcher isOutside(EditorSide side, double distance, Position position) =>
        isA<OutsideTarget>()
            .having((it) => it.side, 'side', side)
            .having((it) => it.distance, 'distance', closeTo(distance, 1e-9))
            .having((it) => it.position, 'position', position);

    test('is none for the text itself', () {
      withLines((find, layoutInfo, _) {
        final EditorLayoutInfo(:contentLeft, :height) = layoutInfo;
        for (final y in [0.0, 0.5, 90.0, height + 0.0]) {
          expect(find(contentLeft + 0.5, y), isNull);
        }
      });
    });

    test('above and below is a line that is not in view yet', () {
      withLines((find, layoutInfo, viewModel) {
        final EditorLayoutInfo(:contentLeft, :height, :width) = layoutInfo;
        for (final x in [-5.0, contentLeft + 50.0, width + 5.0]) {
          expect(find(x, -1), isOutside(.above, 1, const Position(10, 1)));
          final last = viewModel.viewLayout.getLineNumberAtVerticalOffset(
            viewModel.viewLayout.currentScrollTop + height + 30,
          );
          expect(last, inExclusiveRange(12, 40));
          expect(
            find(x, height + 30),
            isOutside(.below, 30, Position(last, last + 1)),
          );
        }
        // Not above the first line
        expect(find(300, -9999), isOutside(.above, 9999, const Position(1, 1)));
      });
    });

    test('beside a line is its start or its end', () {
      for (final minimap in [
        const EditorMinimapOptions(enabled: false),
        const EditorMinimapOptions(side: .left),
        const EditorMinimapOptions(side: .right),
      ]) {
        withLines(options: EditorOptions(minimap: minimap), (
          find,
          layoutInfo,
          viewModel,
        ) {
          final EditorLayoutInfo(
            :contentLeft,
            :contentWidth,
            :verticalScrollbarWidth,
          ) = layoutInfo;
          final right = contentLeft + contentWidth - verticalScrollbarWidth;
          double rowOf(int line) =>
              viewModel.viewLayout.getVerticalOffsetForLineNumber(line) -
              viewModel.viewLayout.currentScrollTop +
              5;
          for (final (line, start, end) in const [(12, 1, 13), (14, 15, 1)]) {
            final y = rowOf(line);
            for (final distance in [0.0, 7.0]) {
              expect(
                find(contentLeft - distance, y),
                isOutside(.left, distance, Position(line, start)),
              );
              expect(
                find(right + distance, y),
                isOutside(.right, distance, Position(line, end)),
              );
            }
            expect(find(right - 0.5, y), isNull);
          }
        });
      }
    });

    test('is the side of the room between two lines that is selected', () {
      withLines((find, _, viewModel) {
        viewModel.changeWhitespace(
          (accessor) => accessor.insertWhitespace(
            10,
            ordinal: 0,
            height: 60,
            minWidth: 0,
          ),
        );
        viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: viewModel.viewLayout
              .getVerticalOffsetForLineNumber(11)
              .toDouble(),
        );
        // It is nearer to the line below.
        for (final (start, position) in const [
          (Position(12, 1), Position(10, 11)),
          (Position(5, 1), Position(11, 1)),
        ]) {
          expect(find(300, -10, start), isOutside(.above, 10, position));
        }
      });
    });

    test('knows its side', () {
      expect(
        {for (final side in EditorSide.values) side: side.isVertical},
        {
          EditorSide.above: true,
          EditorSide.below: true,
          EditorSide.left: false,
          EditorSide.right: false,
        },
      );
      expect(
        {for (final side in EditorSide.values) side: side.isBackwards},
        {
          EditorSide.above: true,
          EditorSide.below: false,
          EditorSide.left: true,
          EditorSide.right: false,
        },
      );
    });
  });

  test('an injected text that wraps belongs to the end of the line above', () {
    _withText(
      ['abc'],
      options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
      (find, _, viewModel, model) {
        _inject(model, const Position(1, 4), ' x xx');
        expect(
          [for (var i = 1; i <= 2; i++) viewModel.getLineContent(i)],
          ['abc ', 'x xx'],
        );
        for (final left in const [2.0, 11.0, 24.0]) {
          final target = find(left, 25) as TextTarget;
          expect(target.position, const Position(1, 4), reason: '$left');
          expect(target.injectedText?.content, ' x xx');
        }
      },
    );
  });

  test('the indentation of a wrapped line belongs to its first character', () {
    _withText(
      ['    one two'],
      options: EditorOptions(
        wordWrap: .wordWrapColumn,
        wordWrapColumn: 9,
        wrappingIndent: .same,
      ),
      (find, text, viewModel, model) {
        expect(viewModel.getLineMinColumn(2), 5);
        final line = viewModel.viewLayout.getVerticalOffsetForLineNumber(2);
        expect(find(12, line + 5.0).position, const Position(2, 5));
      },
    );
  });

  test('a cursor is hit before the character on which it stands', () {
    _withText(['abc'], (find, text, _, _) {
      expect(find(18).position, const Position(1, 3));
      text.cursors = [
        (
          position: const Position(1, 2),
          left: 10,
          top: 0,
          width: 10,
          height: 9,
        ),
      ];
      expect(find(18).position, const Position(1, 2));
      expect(find(18).range, const Range(1, 2, 1, 2));
      expect(find(18, 12).position, const Position(1, 3));
      expect(find(21).position, const Position(1, 3));
    });
  });

  test('where two cursors touch, the one that begins there is hit', () {
    _withText(['abc'], (find, text, _, _) {
      PaintedCursor block(int column) => (
        position: Position(1, column),
        left: 10.0 * (column - 1),
        top: 0,
        width: 10,
        height: 9,
      );
      for (final columns in const [
        [2, 3],
        [3, 2],
      ]) {
        text.cursors = columns.map(block).toList();
        expect(find(19).position, const Position(1, 2));
        expect(find(20).position, const Position(1, 3));
        expect(find(30).position, const Position(1, 3));
      }
    });
  });

  test('a cursor is hit up to its edges', () {
    _withText(['abc'], (find, text, _, _) {
      text.cursors = [
        (
          position: const Position(1, 1),
          left: 10,
          top: 4,
          width: 10,
          height: 9,
        ),
      ];
      for (final (left, y) in const [(10.0, 4.0), (20.0, 12.9)]) {
        expect(find(left, y).position, const Position(1, 1));
      }
      for (final (left, y) in const [
        (9.9, 8.0), (20.1, 8.0), (15.0, 3.9), (15.0, 13.0), //
      ]) {
        expect(find(left, y).position, isNot(const Position(1, 1)));
      }
    });
  });

  test('nothing is known of a line that is not on the screen', () {
    _withText(['abc'], isEmpty: true, (find, _, _, _) {
      final target = find(12);
      expect(target, isA<UnknownTarget>());
      expect((target.position, target.range), (null, null));
    });
  });
}

void _inject(TextModel model, Position position, String content) =>
    model.deltaDecorations(const [], [
      ModelDeltaDecoration(
        range: .fromPositions(position),
        options: ModelDecorationOptions(
          description: 'inlay-hint',
          after: InjectedTextOptions(content: content),
          showIfCollapsed: true,
        ),
      ),
    ]);

Matcher _isEmpty(Position position, {required double distance}) =>
    isA<EmptyTarget>()
        .having((it) => it.position, 'position', position)
        .having((it) => it.distanceToText, 'distanceToText', distance)
        .having((it) => it.isOutsideLines, 'isOutsideLines', isFalse);
