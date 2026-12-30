@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor_common.dart'
    show PartialViewCursorState, SingleCursorState;
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/selections/selections.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kFocused = Color(0xFF0000FF);

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late SelectionsOverlay overlay;
  tearDown(() {
    overlay.dispose();
    editor.dispose();
  });

  void setColors(
    Map<String, String> colors, {
    EditorColorScheme type = .dark,
  }) => editor.setTheme(
    // As the view does it, which is not there.
    editor.context.theme.value = DefaultColorTheme(colorRegistry, type, colors),
  );

  void create(
    String text, {
    EditorOptions? options,
    double width = 400,
    double height = 240,
    double pixelRatio = 2,
  }) {
    editor = TestEditor(
      text,
      options: options,
      width: width,
      height: height,
      pixelRatio: pixelRatio,
      styleOfDecoration: (className) => switch (className.split('-')) {
        ['wide', final width] => PartStyle(emptyWidth: double.parse(width)),
        _ => null,
      },
      hasOnlyLines: true,
    );
    overlay = SelectionsOverlay(editor.context);
  }

  /// Moves what is behind a column of a line to the right.
  void widen(int lineNumber, int column, int width) =>
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: Range(lineNumber, column, lineNumber, column),
          options: ModelDecorationOptions(
            description: 'test',
            beforeContentClassName: 'wide-$width',
            showIfCollapsed: true,
          ),
        ),
      ]);

  void select(List<Selection> selections) =>
      editor.viewModel.setSelections('test', selections);

  Future<TestPicture> draw() {
    editor.prepare();
    editor.prepareParts([overlay]);
    return editor.drawPart(overlay);
  }

  int left() => editor.configuration.options.get(.layoutInfo).contentLeft;

  /// From where to where the row at [y] is painted, from the start of the text.
  List<(int, int)> rowOf(TestPicture picture, int y) {
    final result = <(int, int)>[];
    int? start;
    for (var x = 0; x <= picture.width; x++) {
      // More than half of the pixel, or nearly nothing at a round corner
      final isPainted = x < picture.width && picture.colorAt(x, y).a > 0.2;
      if (isPainted) {
        start ??= x;
      } else if (start != null) {
        result.add((start - left(), x - left()));
        start = null;
      }
    }
    return result;
  }

  /// The rows in the middle of the first [count] lines.
  Future<List<List<(int, int)>>> rows(int count) async {
    final picture = await draw();
    return [for (var i = 0; i < count; i++) rowOf(picture, i * 24 + 12)];
  }

  /// Which of the pixels in the corners of a box is painted: `.` for a round
  /// corner, `#` for a sharp one, and `+` if also the angle beside it is filled.
  /// Above left and right, then below.
  String cornersOf(TestPicture picture, Rect box) {
    String cornerAt(double x, double y, int outwards) {
      bool isPainted(num x) =>
          picture.colorAt(left() + x.toInt(), y.toInt()).a > 0.15;
      return isPainted(x + outwards)
          ? '+'
          : isPainted(x)
          ? '#'
          : '.';
    }

    return [
      cornerAt(box.left, box.top, -1),
      cornerAt(box.right - 1, box.top, 1),
      cornerAt(box.left, box.bottom - 1, -1),
      cornerAt(box.right - 1, box.bottom - 1, 1),
    ].join();
  }

  Rect line(int number, double left, double right) =>
      .fromLTRB(left, (number - 1) * 24, right, number * 24);

  group('SelectionsOverlay', () {
    test('is behind the selected characters', () async {
      create('abcdef\nabc');
      select(const [Selection(1, 2, 1, 5)]);
      expect(await rows(2), [
        [(12, 48)],
        isEmpty,
      ]);
      select(const [Selection(1, 2, 1, 2)]);
      expect(await rows(1), [isEmpty]);
    });

    test('has the end of a line as a character', () async {
      create('abcdef\n\nabc');
      select(const [Selection(3, 3, 1, 2)]);
      expect(await rows(3), [
        [(12, 84)],
        [(0, 12)],
        [(0, 24)],
      ]);
    });

    test('is there for each cursor', () async {
      create('abcdef\nabc');
      select(const [
        Selection(1, 1, 1, 3),
        Selection(1, 4, 1, 5),
        Selection(2, 1, 2, 1),
        Selection(2, 2, 2, 3),
      ]);
      expect(await rows(2), [
        [(0, 24), (36, 48)],
        [(12, 24)],
      ]);
    });

    test('leaves a pixel free between two lines of several', () async {
      create('abcdef\nabc\nabc\nabc');
      select(const [Selection(1, 1, 3, 3), Selection(4, 1, 4, 3)]);
      final picture = await draw();
      expect(
        [
          for (var y = 0; y < 100; y++)
            if (rowOf(picture, y).isEmpty) y,
        ],
        [0, 71, 72, 96, 97, 98, 99],
      );
      select(const [Selection(1, 1, 3, 3)]);
      expect(rowOf(await draw(), 0), isNotEmpty);
      // Also at the end of one that has only two lines
      select(const [Selection(1, 1, 2, 3), Selection(4, 1, 4, 3)]);
      expect(rowOf(await draw(), 47), isEmpty);
    });

    test('has round corners where nothing is beside it', () async {
      create('abcdef');
      select(const [Selection(1, 2, 1, 5)]);
      final picture = await draw();
      expect(cornersOf(picture, line(1, 12, 48)), '....');
      // For 3 pixels
      expect(picture.colorAt(left() + 12 + 2, 0).a, lessThan(0.5));
      expect(picture.colorAt(left() + 12 + 3, 0).a, closeTo(0.5, 0.01));
    });

    test('has the shape of a corner in a filled angle', () async {
      create('abc\nabcdef');
      select(const [Selection(1, 1, 2, 7)]);
      final picture = await draw();
      bool isPainted(int x, int y) =>
          picture.colorAt(left() + 48 + x, 24 - y).a > 0.2;
      expect(isPainted(0, 1), isTrue);
      // Its round side is towards the outside.
      expect(isPainted(2, 1), isFalse);
      expect(isPainted(1, 2), isFalse);
    });

    test('fills the angles towards a line that reaches further', () async {
      create('abcdefghi\nabcdefghijk\nabcdef');
      select(const [Selection(1, 4, 3, 3)]);
      final picture = await draw();
      // The first begins to the right of the second, and ends before it.
      expect(cornersOf(picture, line(1, 36, 120)), '..++');
      expect(cornersOf(picture, line(2, 0, 144)), '..#.');
      expect(cornersOf(picture, line(3, 0, 24)), '#+..');
    });

    test('goes on straight towards a line that ends there too', () async {
      create('abc\nabc\nabc\nabc');
      select(const [Selection(1, 1, 3, 4)]);
      final picture = await draw();
      expect(cornersOf(picture, line(1, 0, 48)), '..##');
      expect(cornersOf(picture, line(2, 0, 48)), '###.');
      expect(cornersOf(picture, line(3, 0, 36)), '#+..');
    });

    test('fills no angle at a line that ends before it begins', () async {
      create('abcdefghi\nabc');
      select(const [Selection(1, 8, 2, 3)]);
      final picture = await draw();
      expect(cornersOf(picture, line(1, 84, 120)), '....');
      expect(cornersOf(picture, line(2, 0, 24)), '....');
      // Also where they touch
      select(const [Selection(1, 3, 2, 3)]);
      expect(cornersOf(await draw(), line(1, 24, 120)), '....');
    });

    test('is nothing in a row at whose end it begins', () async {
      create(
        'abcdefghijklmnop\nabc',
        options: EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 8),
      );
      // As a drag from the last line up to the right of the first row leaves it.
      editor.viewModel.setCursorStates('test', .explicit, [
        PartialViewCursorState(
          SingleCursorState(
            const Range(3, 3, 3, 3),
            .simple,
            0,
            const Position(1, 9),
            0,
          ),
        ),
      ]);
      expect(editor.viewSelections, const [Selection(3, 3, 1, 9)]);
      final picture = await draw();
      // The next row reaches further, but no angle is filled towards it.
      expect(rowOf(picture, 24 + 12), [(0, 108)]);
      expect(
        picture.inkIn(.fromLTWH(0, 0, picture.width.toDouble(), 24)),
        isNull,
      );
      expect(cornersOf(picture, line(2, 0, 108)), '..#.');
    });

    group('beside a text from right to left', () {
      // Its first characters are on its right side.
      const hebrew = '\u05d0\u05d1\u05d2\u05d3\u05d4\u05d5\u05d6\u05d7';

      Future<(int, int)> second() async => rowOf(await draw(), 24 + 12).single;

      test('fills an angle at the start too', () async {
        create('${'x' * 20}\n$hebrew');
        select(const [Selection(1, 1, 2, 4)]);
        final (from, to) = await second();
        expect(from, greaterThan(12));
        expect(
          cornersOf(await draw(), line(2, from.toDouble(), to.toDouble())),
          '++..',
        );
      });

      test('goes on straight at the start', () async {
        create('ab cd\n$hebrew');
        select(const [Selection(1, 4, 2, 4)]);
        final (from, to) = await second();
        widen(1, 2, from - 36);
        final picture = await draw();
        expect(rowOf(picture, 12).single.$1, from);
        expect(
          cornersOf(picture, line(2, from.toDouble(), to.toDouble()))[0],
          '#',
        );
      });

      test('fills nothing where it only touches', () async {
        create('ab\n$hebrew');
        select(const [Selection(1, 1, 2, 4)]);
        final (from, _) = await second();
        widen(1, 2, from - 36);
        final picture = await draw();
        expect(rowOf(picture, 12), [(0, from)]);
        expect(cornersOf(picture, line(1, 0, from.toDouble()))[3], '.');
      });

      test('is nothing where no character of a line is selected', () async {
        create('${'x' * 20}\n$hebrew');
        select(const [Selection(1, 1, 2, 1)]);
        final picture = await draw();
        expect([for (var y = 24; y < 48; y++) ...rowOf(picture, y)], isEmpty);
      });
    });

    for (final (fontSize, width, corner) in const [
      (20.0, 2, '#'),
      (20.0, 3, '.'),
      (30.0, 4, '#'),
      (30.0, 5, '.'),
    ]) {
      test('is straight when $width pixels are missing of $fontSize', () async {
        create('abc\nabc', options: EditorOptions(fontSize: fontSize));
        widen(1, 1, width);
        select(const [Selection(1, 1, 2, 4)]);
        editor.model.applyEdits([
          const SingleEditOperation(range: Range(2, 4, 2, 4), text: 'd'),
        ]);
        select(const [Selection(1, 1, 2, 5)]);
        final picture = await draw();
        final (_, right) = rowOf(picture, 12).single;
        final (_, otherRight) = rowOf(picture, 24 + 12).single;
        expect(right - otherRight, width);
        expect(cornersOf(picture, line(1, 0, right.toDouble()))[3], corner);
      });
    }

    test('goes with the characters that a decoration moves', () async {
      create('abcdefgh');
      select(const [Selection(1, 3, 1, 6)]);
      expect(await rows(1), [
        [(24, 60)],
      ]);
      widen(1, 2, 50);
      expect(overlay.shouldRender, isTrue);
      expect(await rows(1), [
        [(74, 110)],
      ]);
    });

    test('goes on straight out of the view, wherever one comes from', () async {
      create(List.filled(50, 'abc').join('\n'), height: 120);
      select(const [Selection(10, 1, 20, 3)]);
      for (final from in const [0.0, 1000.0]) {
        editor.layout.setScrollPosition(.immediate, scrollTop: from);
        await draw();
        editor.layout.setScrollPosition(.immediate, scrollTop: 11 * 24);
        final picture = await draw();
        for (var i = 1; i <= 5; i++) {
          expect(cornersOf(picture, line(i, 0, 48)), '####');
        }
      }
      // It ends there.
      editor.layout.setScrollPosition(.immediate, scrollTop: 9 * 24);
      expect(cornersOf(await draw(), line(1, 0, 48)), '..##');
      editor.layout.setScrollPosition(.immediate, scrollTop: 15 * 24);
      expect(cornersOf(await draw(), line(5, 0, 24)), '#+..');
    });

    test('has sharp corners if the user wants that', () async {
      create('abcdef\nabc', options: EditorOptions(roundedSelection: false));
      select(const [Selection(1, 2, 2, 3)]);
      final picture = await draw();
      expect(cornersOf(picture, line(1, 12, 84)), '####');
      expect(cornersOf(picture, line(2, 0, 24)), '####');
    });

    test('has sharp corners in high contrast', () async {
      create('abcdef\nabc');
      setColors(const {}, type: .highContrastDark);
      select(const [Selection(1, 2, 2, 3)]);
      expect(cornersOf(await draw(), line(1, 12, 84)), '####');
    });

    test('has sharp corners where the direction changes', () async {
      create('abc\u05d0\u05d1def\nabc');
      select(const [Selection(1, 5, 2, 3)]);
      final picture = await draw();
      expect(rowOf(picture, 12), hasLength(2));
      expect(cornersOf(picture, line(2, 0, 24)), '####');
    });

    test('has another color with the focus', () async {
      create('abc');
      setColors(const {'editor.selectionBackground': '#0000ff'});
      select(const [Selection(1, 1, 1, 4)]);
      final without = (await draw()).colorAt(left() + 18, 12);
      expect(without.a, closeTo(0.5, 0.01));
      editor.viewModel.hasFocus = true;
      expect(overlay.shouldRender, isTrue);
      expect((await draw()).colorAt(left() + 18, 12), _kFocused);
    });

    test('paints nothing twice where two selections touch', () async {
      create('abcdef\nabcdefghi');
      select(const [Selection(1, 1, 1, 3), Selection(1, 3, 2, 9)]);
      setColors(const {'editor.selectionBackground': '#0000ff'});
      final picture = await draw();
      expect(
        {
          for (var x = left(); x < left() + 120; x++)
            for (var y = 0; y < 48; y++) picture.colorAt(x, y).a,
        }.every((alpha) => alpha < 0.51),
        isTrue,
      );
    });

    for (final pixelRatio in const [1.25, 1.5]) {
      test('has no seam between lines at a scale of $pixelRatio', () async {
        create(
          List.filled(9, 'abc').join('\n'),
          options: EditorOptions(lineHeight: 25, roundedSelection: false),
          pixelRatio: pixelRatio,
        );
        setColors(const {'editor.inactiveSelectionBackground': '#0000ff'});
        select(const [Selection(1, 1, 8, 4)]);
        editor
          ..prepare()
          ..prepareParts([overlay]);
        final picture = await editor.drawPart(overlay, scale: pixelRatio);
        final x = ((left() + 18) * pixelRatio).toInt();
        final bottom = (8 * 25 * pixelRatio).round();
        expect([
          for (var y = 0; y < bottom; y++)
            if (picture.colorAt(x, y) != _kFocused) y,
        ], isEmpty);
        expect(picture.colorAt(x, bottom).a, 0);
      });
    }

    test('scrolls with the lines', () async {
      create(List.filled(100, 'x' * 100).join('\n'));
      select(const [Selection(50, 11, 50, 21)]);
      editor.prepare();
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 48 * 24 + 10,
        scrollLeft: 30,
      );
      final picture = await draw();
      expect(rowOf(picture, 13), isEmpty);
      expect(rowOf(picture, 26), [(90, 210)]);
      expect(rowOf(picture, 38), isEmpty);
    });

    test('is painted again when it goes, and not without one', () {
      create('ab');
      bool isPaintedAgain() {
        editor
          ..prepare()
          ..prepareParts([overlay..forceShouldRender()]);
        return overlay.hasChanged;
      }

      isPaintedAgain();
      expect(isPaintedAgain(), isFalse);
      select(const [Selection(1, 1, 1, 2)]);
      expect(isPaintedAgain(), isTrue);
      select(const [Selection(1, 1, 1, 1)]);
      expect(isPaintedAgain(), isTrue);
      expect(isPaintedAgain(), isFalse);
    });

    test('knows what concerns it', () {
      create('abc\nabc\nabc');
      bool hasChanged() {
        final result = overlay.shouldRender;
        editor
          ..prepare()
          ..prepareParts([overlay]);
        return result;
      }

      void insert(Range range, String text) => editor.model.applyEdits([
        SingleEditOperation(range: range, text: text),
      ]);

      hasChanged();
      expect(hasChanged(), isFalse);
      select(const [Selection(2, 1, 2, 1)]);
      expect(hasChanged(), isFalse);
      insert(const Range(1, 1, 1, 1), 'x');
      expect(hasChanged(), isFalse);

      select(const [Selection(2, 1, 2, 3)]);
      expect(hasChanged(), isTrue);
      insert(const Range(1, 1, 1, 1), 'x');
      expect(hasChanged(), isTrue);
      select(const [Selection(2, 1, 2, 1)]);
      expect(hasChanged(), isTrue);
      select(const [Selection(2, 2, 2, 2)]);
      expect(hasChanged(), isFalse);

      const events = [
        ViewDecorationsChangedEvent(
          affectsMinimap: false,
          affectsOverviewRuler: false,
          affectsGlyphMargin: false,
          affectsLineNumber: false,
        ),
        ViewLinesChangedEvent(fromLineNumber: 1, count: 1),
        ViewTokensChangedEvent([(fromLineNumber: 1, toLineNumber: 1)]),
        ViewTokensColorsChangedEvent(),
      ];
      for (final isSelected in [false, true]) {
        select([Selection(2, 1, 2, isSelected ? 2 : 1)]);
        hasChanged();
        for (final event in events) {
          overlay.handleEvents([event]);
          expect(hasChanged(), isSelected, reason: '$event');
        }
        overlay.handleEvents([
          const ViewTokensChangedEvent([
            (fromLineNumber: 99, toLineNumber: 99),
          ]),
        ]);
        expect(hasChanged(), isFalse);
      }
    });
  });
}
