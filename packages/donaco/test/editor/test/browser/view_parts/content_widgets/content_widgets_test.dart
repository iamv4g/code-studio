import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../test_code_editor.dart';

ContentWidget _widgetAt(
  int lineNumber,
  int column, {
  Position? secondary,
  ContentWidgetPreference preference = .below,
  PositionAffinity? affinity,
}) => ContentWidget(
  position: ContentWidgetPosition(
    Position(lineNumber, column),
    secondaryPosition: secondary,
    preference: preference,
    affinity: affinity,
  ),
);

/// Counts how often [widgets] tell of a change while [action] runs.
int _countChanges(ContentWidgets widgets, void Function() action) {
  var count = 0;
  final listener = widgets.onDidChange.listen((_) => count++);
  action();
  listener.dispose();
  return count;
}

void _withWidgets(
  String text,
  void Function(ContentWidgets widgets, TestCodeEditor editor) callback, {
  EditorOptions? options,
}) => withTestCodeEditor(text, options: options, (editor) {
  final widgets = ContentWidgets()..attachTo(editor.viewModel);
  try {
    callback(widgets, editor);
  } finally {
    widgets.dispose();
  }
});

/// Every character is ten pixels wide.
List<ContentWidgetInView> _find(
  ContentWidgets widgets, {
  int from = 1,
  int to = 100,
  List<Position>? asked,
}) => widgets.findInView(
  startLineNumber: from,
  endLineNumber: to,
  getLeftOf: (position) {
    asked?.add(position);
    return (position.column - 1) * 10;
  },
);

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('ContentWidgetPosition', () {
    test('is equal to one with the same values', () {
      const position = ContentWidgetPosition(
        Position(1, 2),
        secondaryPosition: Position(1, 1),
        preference: .above,
        affinity: .left,
      );
      // ignore: prefer_const_constructors
      final same = ContentWidgetPosition(
        const Position(1, 2),
        secondaryPosition: const Position(1, 1),
        preference: .above,
        affinity: .left,
      );
      expect(same, position);
      expect(same.hashCode, position.hashCode);
      for (final other in const [
        ContentWidgetPosition(
          Position(1, 3),
          secondaryPosition: Position(1, 1),
          preference: .above,
          affinity: .left,
        ),
        ContentWidgetPosition(
          Position(1, 2),
          preference: .above,
          affinity: .left,
        ),
        ContentWidgetPosition(
          Position(1, 2),
          secondaryPosition: Position(1, 1),
          preference: .below,
          affinity: .left,
        ),
        ContentWidgetPosition(
          Position(1, 2),
          secondaryPosition: Position(1, 1),
          preference: .above,
        ),
      ]) {
        expect(other, isNot(position));
      }
    });
  });

  group('a content widget', () {
    test('leaves the focus alone and keeps nothing if nobody asks for it', () {
      final widget = ContentWidget();
      expect(widget.position, isNull);
      expect(widget.focusesText, isFalse);
      expect(widget.keepsWidget, isFalse);
      expect(widget.overflowsEditor, isFalse);
    });

    test('follows its text', () {
      _withWidgets('one\ntwo', (widgets, editor) {
        final widget = _widgetAt(2, 2, secondary: const Position(2, 4));
        widgets.add(widget);
        final changes = _countChanges(
          widgets,
          () => editor.model.applyEdits([
            const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
            const SingleEditOperation(range: Range(2, 1, 2, 1), text: 'xy'),
          ]),
        );
        expect(
          widget.position,
          const ContentWidgetPosition(
            Position(3, 4),
            secondaryPosition: Position(3, 6),
            preference: .below,
          ),
        );
        // The view hears of the text by itself.
        expect(changes, 0);
      });
    });

    test('is at a place that is in the text', () {
      _withWidgets('one\ntwo', (widgets, editor) {
        final widget = _widgetAt(9, 9, secondary: const Position(1, 0));
        expect(widget.position!.position, const Position(9, 9));
        widgets.add(widget);
        expect(widget.position!.position, const Position(2, 4));
        expect(widget.position!.secondaryPosition, const Position(1, 1));
        widget.position = const ContentWidgetPosition(
          Position(1, 7),
          preference: .above,
        );
        expect(widget.position!.position, const Position(1, 4));
        editor.model.setValue('a');
        expect(widget.position!.position, const Position(1, 2));
      });
    });

    test('keeps its place when only the ends of the lines change', () {
      _withWidgets('one\ntwo', (widgets, editor) {
        final widget = _widgetAt(2, 3);
        widgets.add(widget);
        editor.model.setEol(.crlf);
        expect(widget.position!.position, const Position(2, 3));
      });
    });

    test('tells when it gets another place', () {
      _withWidgets('one\ntwo', (widgets, _) {
        final widget = _widgetAt(1, 1);
        widgets.add(widget);
        int moveTo(ContentWidgetPosition? position) =>
            _countChanges(widgets, () => widget.position = position);
        expect(moveTo(widget.position), 0);
        expect(moveTo(null), 1);
        expect(widget.position, isNull);
        expect(_find(widgets), isEmpty);
        expect(moveTo(null), 0);
        expect(
          moveTo(
            const ContentWidgetPosition(Position(2, 1), preference: .above),
          ),
          1,
        );
        expect(_find(widgets), hasLength(1));
      });
    });

    test('follows no text any more after its end', () {
      _withWidgets('one\ntwo', (widgets, editor) {
        final widget = _widgetAt(2, 1);
        widgets
          ..add(widget)
          ..remove(widget);
        editor.model.setValue('');
        expect(widget.position!.position, const Position(2, 1));
        widgets
          ..add(widget)
          ..attachTo(null);
        expect(widget.position!.position, const Position(1, 1));
        editor.model.setValue('one\ntwo');
        widget.position = const ContentWidgetPosition(
          Position(5, 5),
          preference: .above,
        );
        // Without a text no place is wrong.
        expect(widget.position!.position, const Position(5, 5));
        expect(_find(widgets), isEmpty);
      });
    });
  });

  group('findInView', () {
    test('has the place of the line in the picture', () {
      _withWidgets('one\ntwo\nthree\n' * 20, (widgets, editor) {
        final widget = _widgetAt(3, 4, secondary: const Position(3, 2));
        widgets.add(widget);
        editor.viewModel.viewLayout
          ..maxLineWidth = 5000
          ..setScrollPosition(.immediate, scrollTop: 10, scrollLeft: 7);
        final [it] = _find(widgets);
        final height = editor.viewModel.viewLayout.getLineHeightForLineNumber(
          3,
        );
        expect(it.widget, same(widget));
        expect((it.left, it.secondaryLeft), (30 - 7, 10 - 7));
        expect(it.top, 2 * height - 10);
        expect(it.lineHeight, height);
      });
    });

    test('has the place below a zone, in a line with a height of its own', () {
      _withWidgets('one\ntwo\nthree', (widgets, editor) {
        final layout = editor.viewModel.viewLayout;
        final height = layout.getLineHeightForLineNumber(1);
        widgets.add(_widgetAt(2, 1));
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(2, 1, 2, 1),
            options: ModelDecorationOptions(description: 'high', lineHeight: 2),
          ),
        ]);
        layout.changeWhitespace(
          (accessor) =>
              accessor.insertWhitespace(1, ordinal: 0, height: 9, minWidth: 0),
        );
        final [it] = _find(widgets);
        expect((it.top, it.lineHeight), (height + 9, 2 * height));
      });
    });

    test('asks nothing about lines that are not in view', () {
      _withWidgets('one\n' * 200, (widgets, _) {
        for (var line = 1; line <= 200; line++) {
          widgets.add(_widgetAt(line, 2));
        }
        final asked = <Position>[];
        final found = _find(widgets, from: 50, to: 52, asked: asked);
        expect(
          [for (final it in found) it.widget.position!.position],
          const [Position(50, 2), Position(51, 2), Position(52, 2)],
        );
        expect(asked, hasLength(3));
      });
    });

    test('has only the wrapped lines that are in view', () {
      _withWidgets(
        'abcdefghijkl',
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 5),
        (widgets, editor) {
          expect(editor.viewModel.lineCount, 3);
          [2, 7, 12].map((column) => _widgetAt(1, column)).forEach(widgets.add);
          expect(
            [for (final it in _find(widgets, from: 2, to: 2)) it.left],
            [10],
          );
          // The second place is in another line of the view.
          final [first, ...] = widgets.all.toList();
          first.position = const ContentWidgetPosition(
            Position(1, 2),
            secondaryPosition: Position(1, 8),
            preference: .above,
          );
          expect(_find(widgets).first.secondaryLeft, isNull);
        },
      );
    });

    test('leaves out what is folded away', () {
      _withWidgets('one\ntwo\nthree', (widgets, editor) {
        widgets
          ..add(_widgetAt(1, 1))
          ..add(_widgetAt(2, 1));
        expect(_find(widgets), hasLength(2));
        editor.viewModel.setHiddenAreas([const Range(2, 1, 2, 1)]);
        expect(_find(widgets).single.widget, widgets.all.first);
      });
    });

    test('leaves out a place of which nothing is known', () {
      _withWidgets('one\ntwo', (widgets, _) {
        widgets
          ..add(_widgetAt(1, 1))
          ..add(_widgetAt(2, 1, secondary: const Position(2, 3)));
        final found = widgets.findInView(
          startLineNumber: 1,
          endLineNumber: 2,
          getLeftOf: (position) => position == const Position(2, 1) ? 0 : null,
        );
        expect(found.single.top, greaterThan(0));
        expect(found.single.secondaryLeft, isNull);
      });
    });

    test('has only those that are asked for', () {
      _withWidgets('one\ntwo', (widgets, _) {
        final [first, second] = [_widgetAt(1, 1), _widgetAt(2, 1)];
        widgets
          ..add(first)
          ..add(second);
        final asked = <Position>[];
        final found = widgets.findInView(
          startLineNumber: 1,
          endLineNumber: 2,
          where: (widget) => widget == second,
          getLeftOf: (position) {
            asked.add(position);
            return 0;
          },
        );
        expect([for (final it in found) it.widget], [second]);
        // Nothing is computed for the others.
        expect(asked, [const Position(2, 1)]);
      });
    });

    test('stands in front of a text that is only shown', () {
      _withWidgets('one', (widgets, editor) {
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 1),
            options: ModelDecorationOptions(
              description: 'injected',
              showIfCollapsed: true,
              before: const InjectedTextOptions(content: 'xyz'),
            ),
          ),
        ]);
        widgets
          ..add(_widgetAt(1, 1, affinity: .leftOfInjectedText))
          ..add(_widgetAt(1, 1, affinity: .right));
        final asked = <Position>[];
        final [before, behind] = _find(widgets, asked: asked);
        expect((before.left, behind.left), (0, 30));
        // The start of a line needs no look into it.
        expect(asked, const [Position(1, 4)]);
      });
    });

    test('has both places on the same side of a text that is only shown', () {
      _withWidgets('onetwo', (widgets, editor) {
        editor.model.deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 4, 1, 4),
            options: ModelDecorationOptions(
              description: 'injected',
              showIfCollapsed: true,
              before: const InjectedTextOptions(content: 'xyz'),
            ),
          ),
        ]);
        for (final affinity in const <PositionAffinity>[.left, .right]) {
          widgets.add(
            _widgetAt(
              1,
              6,
              secondary: const Position(1, 4),
              affinity: affinity,
            ),
          );
        }
        expect(
          [for (final it in _find(widgets)) (it.left, it.secondaryLeft)],
          [(80, 30), (80, 60)],
        );
      });
    });
  });

  group('placeIn', () {
    const editor = WidgetRoom.inEditor(width: 400, height: 300);
    const window = WidgetRoom.inWindow(
      left: 0,
      top: 0,
      right: 800,
      bottom: 600,
      editorLeft: 100,
      editorRight: 500,
    );

    /// The side and the corner of a widget at a line that is 20 pixels high.
    (ContentWidgetSide, double, double) place(
      ContentWidgetPreference preference, {
      WidgetRoom room = editor,
      double left = 50,
      double? secondaryLeft,
      double top = 100,
      double width = 80,
      double height = 60,
    }) {
      final WidgetPlace(:side, left: x, top: y) = ContentWidgetInView(
        _widgetAt(1, 1, preference: preference),
        left: left,
        secondaryLeft: secondaryLeft,
        top: top,
        lineHeight: 20,
      ).placeIn(room, width: width, height: height, characterWidth: 10);
      return (side, x, y);
    }

    test('stands on the side that is wanted', () {
      expect(place(.above), (ContentWidgetSide.above, 50, 40));
      expect(place(.below), (ContentWidgetSide.below, 50, 120));
      expect(place(.exact), (ContentWidgetSide.exact, 50, 100));
      expect(place(.aboveElseBelow), (ContentWidgetSide.above, 50, 40));
      expect(place(.belowElseAbove), (ContentWidgetSide.below, 50, 120));
      expect(place(.aboveElseExact), (ContentWidgetSide.above, 50, 40));
      expect(place(.belowElseExact), (ContentWidgetSide.below, 50, 120));
    });

    test('takes the other side only if there is room and here is none', () {
      expect(place(.aboveElseBelow, top: 60).$1, ContentWidgetSide.above);
      expect(place(.aboveElseBelow, top: 59.5).$1, ContentWidgetSide.below);
      expect(place(.belowElseAbove, top: 220).$1, ContentWidgetSide.below);
      expect(place(.belowElseAbove, top: 220.5).$1, ContentWidgetSide.above);
      // Over the text there is always room.
      expect(place(.aboveElseExact, top: 59.5), (
        ContentWidgetSide.exact,
        50,
        59.5,
      ));
      expect(place(.belowElseExact, top: 220.5), (
        ContentWidgetSide.exact,
        50,
        220.5,
      ));
      // No room anywhere
      expect(place(.aboveElseBelow, height: 250).$1, ContentWidgetSide.above);
      expect(place(.belowElseAbove, height: 250).$1, ContentWidgetSide.below);
      expect(place(.above, top: 0), (ContentWidgetSide.above, 50, -60));
      expect(place(.below, top: 290), (ContentWidgetSide.below, 50, 310));
    });

    test('touches both places', () {
      double left(double secondaryLeft) =>
          place(.below, left: 200, secondaryLeft: secondaryLeft).$2;
      expect(left(200), 200);
      expect(left(180), 180);
      // One character stays at the first place, or at the second.
      expect(left(100), 200 - 80 + 10);
      expect(left(240), 240);
      expect(left(300), 200 + 80 - 10);
    });

    test('is not wider than the room, and stays in it', () {
      expect(place(.below, left: 390).$2, 320);
      expect(place(.below, left: -30).$2, 0);
      // Only where its place is counts there.
      expect(place(.exact, left: 390).$2, 390);
      expect(editor.maxWidth, 400);
      expect(editor.maxHeight, 300);
      // With more it begins at the left side.
      expect(place(.below, width: 500).$2, 0);
    });

    test('counts part of a pixel as a whole one', () {
      expect(place(.above, height: 59.2), (ContentWidgetSide.above, 50, 40));
      expect(place(.below, left: 390, width: 79.1).$2, 320);
    });

    test('has room beside it in a window', () {
      expect(window.maxWidth, 770);
      expect(window.maxHeight, 556);
      expect(place(.aboveElseBelow, room: window, top: 82), (
        ContentWidgetSide.above,
        50,
        22,
      ));
      expect(
        place(.aboveElseBelow, room: window, top: 81.5).$1,
        ContentWidgetSide.below,
      );
      expect(
        place(.belowElseAbove, room: window, top: 498).$1,
        ContentWidgetSide.below,
      );
      expect(
        place(.belowElseAbove, room: window, top: 498.5).$1,
        ContentWidgetSide.above,
      );
      expect(place(.below, room: window, left: 5).$2, 20);
      // It is not above the upper edge, where nobody could reach it.
      expect(place(.above, room: window, top: 50).$3, 22);
      expect(place(.below, room: window, top: 590).$3, 610);
    });

    test('touches the editor', () {
      // The line can have been scrolled far to the side.
      expect(place(.below, room: window, left: 700).$2, 500);
      expect(place(.below, room: window, left: -400).$2, 100 - 80);
      const wide = WidgetRoom.inWindow(
        left: 0,
        top: 0,
        right: 800,
        bottom: 600,
        editorLeft: 0,
        editorRight: 800,
      );
      expect(place(.below, room: wide, left: 790).$2, 785 - 80);
      expect(place(.below, room: wide, left: -400).$2, 15);
    });

    test('has a place in a window that is smaller than its edges', () {
      const room = WidgetRoom.inWindow(
        left: 0,
        top: 0,
        right: 20,
        bottom: 30,
        editorLeft: 0,
        editorRight: 20,
      );
      expect((room.maxWidth, room.maxHeight), (0, 0));
      expect(place(.aboveElseBelow, room: room, width: 0, height: 0), (
        ContentWidgetSide.above,
        15,
        100,
      ));
    });
  });

  test('inWindow counts from there, as large as the editor is shown', () {
    final widget = _widgetAt(1, 1);
    final it = ContentWidgetInView(
      widget,
      left: 10,
      secondaryLeft: 4,
      top: 30,
      lineHeight: 20,
    ).inWindow(left: 100, top: 200, scale: 2);
    expect(it.widget, same(widget));
    expect((it.left, it.secondaryLeft), (120, 108));
    expect((it.top, it.lineHeight), (260, 40));
    expect(
      ContentWidgetInView(
        widget,
        left: 10,
        secondaryLeft: null,
        top: 30,
        lineHeight: 20,
      ).inWindow(left: 1, top: 2).secondaryLeft,
      isNull,
    );
  });

  group('the side of a widget', () {
    late List<ContentWidgetSide?> told;
    ContentWidget create() {
      final widget = _widgetAt(1, 1);
      told = [];
      final listener = widget.onDidChangeSide.listen(told.add);
      addTearDown(listener.dispose);
      return widget;
    }

    test('is there at once, and told of when all are', () {
      _withWidgets('one', (widgets, _) {
        final widget = create();
        final other = _widgetAt(1, 2);
        widgets
          ..add(widget)
          ..add(other);
        expect(widget.side, isNull);
        expect(widgets.setSides(const {}), isFalse);
        expect(widgets.setSides({widget: .below, other: .above}), isTrue);
        expect(
          (widget.side, other.side),
          (ContentWidgetSide.below, ContentWidgetSide.above),
        );
        expect(told, isEmpty);
        widgets
          ..tellSides()
          ..tellSides();
        expect(told, [ContentWidgetSide.below]);
        expect(widgets.setSides({widget: .below, other: .above}), isFalse);
        expect(widgets.setSides({widget: .exact, other: .above}), isTrue);
        // Nobody has heard of it, so nothing is left to be told.
        expect(widgets.setSides({widget: .below, other: .above}), isFalse);
      });
    });

    test('is null when it is not shown any more, or gone', () {
      _withWidgets('one', (widgets, _) {
        final widget = create();
        widgets
          ..add(widget)
          ..setSides({widget: .below})
          ..tellSides();
        expect(widgets.setSides(const {}), isTrue);
        expect(widget.side, isNull);
        widgets
          ..tellSides()
          ..setSides({widget: .above})
          ..tellSides()
          ..remove(widget);
        expect(widget.side, isNull);
        expect(widgets.setSides(const {}), isFalse);
        widgets.tellSides();
        expect(told, [ContentWidgetSide.below, null, ContentWidgetSide.above]);
      });
    });

    test('is that of another editor when it has gone there', () {
      _withWidgets('one', (first, _) {
        _withWidgets('two', (second, _) {
          final widget = create();
          final staying = _widgetAt(1, 1);
          first
            ..add(widget)
            ..add(staying)
            ..setSides({widget: .below, staying: .below})
            ..tellSides()
            ..remove(widget);
          second
            ..add(widget)
            ..setSides({widget: .above});
          expect(first.setSides(const {}), isTrue);
          expect(widget.side, ContentWidgetSide.above);
          expect(staying.side, isNull);
          second.tellSides();
          expect(told, [ContentWidgetSide.below, ContentWidgetSide.above]);
        });
      });
    });

    test('is null after the end of the editor', () {
      final widget = create();
      ContentWidgets()
        ..add(widget)
        ..setSides({widget: .below})
        ..dispose();
      expect(widget.side, isNull);
    });
  });

  test('without a text every place is folded', () {
    _withWidgets('one', (widgets, _) {
      final widget = _widgetAt(1, 1);
      widgets.add(widget);
      expect(widgets.isFolded(widget), isFalse);
      widgets.attachTo(null);
      expect(widgets.isFolded(widget), isTrue);
      expect(widgets.findLineOf(widget), isNull);
    });
  });
}
