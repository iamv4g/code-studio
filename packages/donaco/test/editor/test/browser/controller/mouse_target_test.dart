// Upstream: src/vs/editor/test/browser/controller/mouseTarget.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/mouse_target.dart';
import 'package:donaco/src/editor/common/model.dart';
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
      for (final (left, y) in const [(10.0, 4.0), (20.0, 13.0)]) {
        expect(find(left, y).position, const Position(1, 1));
      }
      for (final (left, y) in const [
        (9.9, 8.0), (20.1, 8.0), (15.0, 3.9), (15.0, 13.1), //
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
