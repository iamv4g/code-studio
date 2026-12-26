@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/selections/selections.dart';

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
    double height = 240,
    double pixelRatio = 2,
  }) {
    editor = TestEditor(
      text,
      options: options,
      height: height,
      pixelRatio: pixelRatio,
      hasOnlyLines: true,
    );
    overlay = SelectionsOverlay(editor.context);
  }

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
    });

    test('has round corners where nothing is beside it', () async {
      create('abcdef');
      select(const [Selection(1, 2, 1, 5)]);
      expect(cornersOf(await draw(), line(1, 12, 48)), '....');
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
    });
  });
}
