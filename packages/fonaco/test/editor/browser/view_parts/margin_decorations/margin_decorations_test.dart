@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view.dart' show PointerPlace;
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kRed = Color(0xFFFF0000);
const _kBlue = Color(0xFF0000FF);

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late Map<String, DecorationStyle> styles;

  /// How often the margin asked to be painted.
  var paints = 0;

  /// The classes whose look was asked for.
  final asked = <String>[];

  setUp(
    () => styles = {
      'red': const DecorationStyle(background: _kRed),
      'blue': const DecorationStyle(background: _kBlue),
      'narrow': const DecorationStyle(background: _kRed, width: 3),
    },
  );

  void create(String text, {EditorOptions? options, double pixelRatio = 1}) {
    final own = editor = TestEditor(
      text,
      pixelRatio: pixelRatio,
      options: EditorOptions(renderLineHighlight: .none)
          .updatedWith(options ?? EditorOptions()),
      boxStyleOfDecoration: (className) {
        asked.add(className);
        return styles[className];
      },
    );
    addTearDown(own.dispose);
    paints = 0;
    asked.clear();
    editor.view.marginLayer.addListener(() => paints++);
  }

  List<String> decorate(
    int first,
    int last, {
    String? margin,
    String? lines,
    String? firstLine,
    List<String> instead = const [],
  }) => editor.model.deltaDecorations(instead, [
    ModelDeltaDecoration(
      range: Range(first, 1, last, 1),
      options: ModelDecorationOptions(
        description: 'test',
        marginClassName: margin,
        linesDecorationsClassName: lines,
        firstLineDecorationClassName: firstLine,
      ),
    ),
  ]);

  EditorLayoutInfo layoutInfo() =>
      editor.configuration.options.get(.layoutInfo);

  Future<TestPicture> draw() {
    editor.view.render();
    return editor.drawLayer(editor.view.marginLayer);
  }

  /// Where [color] begins and ends in the middle of a line, or null.
  (int, int)? runOf(TestPicture picture, int lineNumber, Color color) {
    final found = [
      for (var x = 0; x < picture.width; x++)
        if (picture.colorAt(x, lineNumber * 24 - 2) == color) x,
    ];
    return found.isEmpty ? null : (found.first, found.last + 1);
  }

  test('a strip is over the whole margin, behind the numbers', () async {
    create('a\nb\nc');
    decorate(1, 2, margin: 'red');
    final picture = await draw();
    final EditorLayoutInfo(:contentLeft, :lineNumbersLeft, :lineNumbersWidth) =
        layoutInfo();
    expect(runOf(picture, 1, _kRed), (0, contentLeft));
    expect(runOf(picture, 2, _kRed), (0, contentLeft));
    expect(runOf(picture, 3, _kRed), isNull);
    final number = [
      for (var y = 0; y < 24; y++)
        for (
          var x = lineNumbersLeft;
          x < lineNumbersLeft + lineNumbersWidth;
          x++
        )
          if (picture.colorAt(x, y) != _kRed) x,
    ];
    expect(number, isNotEmpty);
  });

  test('a line decoration is beside the number, over a strip', () async {
    create('a\nb');
    decorate(1, 2, margin: 'red', firstLine: 'blue');
    final picture = await draw();
    final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) = layoutInfo();
    expect(runOf(picture, 1, _kBlue), (
      decorationsLeft,
      decorationsLeft + decorationsWidth,
    ));
    expect(runOf(picture, 2, _kBlue), isNull);
  });

  test('it follows the options of the margin', () async {
    create(
      'a',
      options: EditorOptions(
        glyphMargin: false,
        folding: false,
        lineNumbers: .off,
        lineDecorationsWidth: const .pixels(7),
      ),
    );
    decorate(1, 1, lines: 'blue');
    expect(runOf(await draw(), 1, _kBlue), (0, 7));
  });

  test('it is as wide as its look says, on each screen', () async {
    // A line of 3 pixels is 4 of the screen wide, which are less than 3 of ours.
    const line = DecorationLine(_kRed, width: 3);
    styles['lines'] = const DecorationStyle(width: 0, left: line, right: line);
    create('a\nb', options: EditorOptions(lineNumbers: .off), pixelRatio: 1.5);
    decorate(1, 1, lines: 'narrow');
    decorate(2, 2, lines: 'lines');
    editor.view.render();
    final EditorLayoutInfo(:decorationsLeft) = layoutInfo();
    for (final (x, y, isThere) in [
      (2.9, 12.0, true),
      (3.0, 12.0, false),
      (5.3, 36.0, true),
      (5.4, 36.0, false),
    ]) {
      expect(
        editor.view.getTargetAt(Offset(decorationsLeft + x, y)),
        isThere ? isA<MarginTarget>() : isA<EmptyTarget>(),
        reason: '$x, $y',
      );
    }
    final picture = await editor.drawLayer(editor.view.marginLayer);
    Color at(int x, int y) => picture.colorAt(decorationsLeft + x, y);
    expect(
      [for (var x = 0; x < 4; x++) at(x, 12) == _kRed],
      [true, true, true, false],
    );
    expect(at(4, 36), _kRed);
    expect(at(5, 36), isNot(_kRed));
  });

  test('an edit moves it', () async {
    create('a\nb');
    decorate(2, 2, lines: 'blue');
    expect(runOf(await draw(), 2, _kBlue), isNotNull);
    editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
    ], (_) => null);
    final picture = await draw();
    expect(runOf(picture, 2, _kBlue), isNull);
    expect(runOf(picture, 3, _kBlue), isNotNull);
  });

  test('the margin is painted again only when something is different', () {
    create('a\nb');
    editor.view.render();
    final ids = decorate(1, 1, lines: 'blue');
    paints = 0;
    editor.view.render();
    expect(paints, 1);
    // The same at the same place
    decorate(1, 1, lines: 'blue', instead: ids);
    editor.view.render();
    expect(paints, 1);
    decorate(2, 2, margin: 'red');
    editor.view.render();
    expect(paints, 2);
    editor.model.pushEditOperations(null, [
      const SingleEditOperation(range: Range(1, 2, 1, 2), text: 'x'),
    ], (_) => null);
    editor.view.render();
    expect(paints, 2);
  });

  test('the focus and the cursor do not concern it', () {
    create('a\nb');
    decorate(1, 2, margin: 'red', lines: 'blue');
    editor.view.render();
    expect(asked.toSet(), {'red', 'blue'});
    asked.clear();
    editor.viewModel
      ..hasFocus = true
      ..setSelections('test', const [Selection(2, 1, 2, 1)]);
    editor.view.render();
    expect(asked, isEmpty);
  });

  test('a decoration that goes to another line is painted there', () async {
    create('a\nb');
    final ids = decorate(1, 1, lines: 'blue');
    editor.view.render();
    decorate(2, 2, lines: 'blue', instead: ids);
    paints = 0;
    final picture = await draw();
    expect(paints, 1);
    expect(runOf(picture, 1, _kBlue), isNull);
    expect(runOf(picture, 2, _kBlue), isNotNull);
  });

  group('the mouse', () {
    /// What is at a distance from where line decorations begin.
    MouseTarget at(int x, double y) => editor.view.getTargetAt(
      Offset(layoutInfo().decorationsLeft + x.toDouble(), y),
    );
    final isOnDecoration = isA<MarginTarget>().having(
      (it) => it.part,
      'part',
      MarginPart.lineDecorations,
    );

    test('finds a line decoration, also one that paints nothing', () {
      create('a\nb\nc');
      decorate(1, 1, lines: 'blue');
      decorate(2, 2, lines: 'unknown');
      expect(at(0, 12), isNot(isOnDecoration));
      expect(at(1, 12), isOnDecoration);
      expect(at(1, 36), isOnDecoration);
      expect(at(1, 60), isA<EmptyTarget>());
      final EditorLayoutInfo(:decorationsLeft, :contentLeft) = layoutInfo();
      expect(at(contentLeft - decorationsLeft - 1, 12), isOnDecoration);
      expect(at(contentLeft - decorationsLeft, 12), isNot(isOnDecoration));
      expect(
        at(-1, 12),
        isA<MarginTarget>().having(
          (it) => it.part,
          'part',
          MarginPart.lineNumbers,
        ),
      );
    });

    test('finds it only where it is', () {
      styles['outside'] = const DecorationStyle(
        width: 3,
        left: DecorationLine(_kRed, width: 2),
        right: DecorationLine(_kRed, width: 2),
        hasLinesOutside: true,
      );
      create(
        'a\nb',
        options: EditorOptions(
          padding: const EditorPadding(top: 10, bottom: 10),
        ),
      );
      decorate(1, 1, lines: 'narrow');
      decorate(2, 2, lines: 'outside');
      expect(at(2, 20), isOnDecoration);
      expect(at(3, 20), isA<EmptyTarget>());
      expect(at(6, 40), isOnDecoration);
      expect(at(7, 40), isA<EmptyTarget>());
      // In the room above the first line
      expect(at(1, 5), isNot(isOnDecoration));
      expect(at(1, 10), isOnDecoration);
      // Below the last one
      expect(at(1, 57), isOnDecoration);
      expect(at(1, 58), isNot(isOnDecoration));
    });

    test('does not find it behind the lines around a sign', () {
      const line = DecorationLine(_kRed, width: 2);
      styles['outside'] = const DecorationStyle(
        left: line,
        right: line,
        hasLinesOutside: true,
      );
      styles['inside'] = const DecorationStyle(left: line, right: line);
      create('a\nb\nc', options: EditorOptions(lineNumbers: .off));
      decorate(1, 3, lines: 'blue');
      void sign(int lineNumber, String className) {
        editor.model.deltaDecorations([], [
          ModelDeltaDecoration(
            range: Range(lineNumber, 1, lineNumber, 1),
            options: ModelDecorationOptions(
              description: 'test',
              glyphMarginClassName: className,
            ),
          ),
        ]);
      }

      sign(1, 'outside');
      sign(2, 'inside');
      // The lines go on for 4 pixels, of which the first is still the lane.
      expect(at(0, 12), isNot(isOnDecoration));
      expect(at(1, 12), isA<EmptyTarget>());
      expect(at(3, 12), isA<EmptyTarget>());
      expect(at(4, 12), isOnDecoration);
      expect(at(1, 36), isOnDecoration);
      expect(at(1, 60), isOnDecoration);
    });

    test('finds it in a text that is scrolled, and in higher lines', () {
      create(List.filled(100, 'a').join('\n'));
      decorate(50, 50, lines: 'blue');
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(50, 1, 50, 1),
          options: ModelDecorationOptions(description: 'test', lineHeight: 2),
        ),
      ]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 48 * 24);
      expect(at(1, 23), isNot(isOnDecoration));
      expect(at(1, 24), isOnDecoration);
      expect(at(1, 71), isOnDecoration);
      expect(at(1, 72), isNot(isOnDecoration));
    });

    test('goes to the text where no line has one', () {
      create('a\nb');
      expect(at(1, 12), isA<EmptyTarget>());
      final ids = decorate(1, 1, lines: 'blue');
      expect(at(1, 12), isOnDecoration);
      editor.model.deltaDecorations(ids, []);
      expect(at(1, 12), isA<EmptyTarget>());
    });

    test('is over the text pointer only without a decoration', () {
      create('a\nb');
      decorate(1, 1, lines: 'blue');
      Offset place(double y) => Offset(layoutInfo().decorationsLeft + 1.0, y);
      editor.view.render();
      expect(editor.view.getPointerPlaceAt(place(12)), PointerPlace.elsewhere);
      expect(editor.view.getPointerPlaceAt(place(36)), PointerPlace.besideText);
    });
  });

  group('An arrow that folds lines', () {
    /// How strong the strongest pixel of the arrow beside a line is, from 0 to 1.
    Future<double> strengthAt(int lineNumber) async {
      final picture = await draw();
      final EditorLayoutInfo(:decorationsLeft, :contentLeft) = layoutInfo();
      final background = picture.colorAt(0, 0);
      var result = 0.0;
      for (var y = (lineNumber - 1) * 24; y < lineNumber * 24; y++) {
        for (var x = decorationsLeft; x < contentLeft; x++) {
          final red = picture.colorAt(x, y).r;
          result = math.max(result, (red - background.r) / (1 - background.r));
        }
      }
      return result;
    }

    setUp(
      () => styles = {
        'open': const DecorationStyle(
          arrow: FoldingArrow(isCollapsed: false, color: _kRed),
        ),
        'always': const DecorationStyle(showsArrowAlways: true),
      },
    );

    test('comes and goes with the mouse over the margin', () async {
      create('a\nb');
      decorate(1, 1, firstLine: 'open');
      expect(await strengthAt(1), 0);
      editor.view.onMouseOver(const Offset(2, 200));
      expect(editor.isWaitingForFrame, isTrue);
      editor.nextFrame(250);
      // As `ease` in CSS has it
      expect(await strengthAt(1), closeTo(0.8, 0.05));
      expect(await strengthAt(2), 0);
      // It turns round on the way, and then needs as much less.
      editor.view.onMouseOver(Offset(layoutInfo().contentLeft + 1, 200));
      editor.nextFrame(200);
      expect(await strengthAt(1), closeTo(0.16, 0.05));
      editor.nextFrame(250);
      expect(await strengthAt(1), 0);
      expect(editor.isWaitingForFrame, isFalse);

      editor.view.onMouseOver(const Offset(2, 200));
      editor.nextFrame(500);
      expect(await strengthAt(1), closeTo(1, 0.02));
      expect(editor.isWaitingForFrame, isFalse);
      editor.view.onMouseOver(null);
      editor.nextFrame(500);
      expect(await strengthAt(1), 0);
    });

    test(
      'is always there if a class says so, and then nothing fades',
      () async {
        create('a\nb');
        decorate(1, 1, firstLine: 'open always');
        expect(await strengthAt(1), closeTo(1, 0.02));
        paints = 0;
        editor.view.onMouseOver(const Offset(2, 200));
        expect(editor.isWaitingForFrame, isFalse);
        expect(paints, 0);
      },
    );

    test('is in front of a background', () async {
      styles['back'] = const DecorationStyle(background: _kBlue);
      create('a\nb');
      decorate(1, 1, firstLine: 'open back');
      editor.view.onMouseOver(const Offset(2, 200));
      editor.nextFrame(500);
      final picture = await draw();
      final EditorLayoutInfo(:decorationsLeft, :contentLeft) = layoutInfo();
      final colors = [
        for (var y = 0; y < 24; y++)
          for (var x = decorationsLeft; x < contentLeft; x++)
            picture.colorAt(x, y),
      ];
      expect(colors, contains(_kBlue));
      expect(colors.any((color) => color.r > 0.7), isTrue);
    });

    test('leaves room for the signs of changed lines in a narrow lane', () {
      create(
        'a\nb',
        options: EditorOptions(lineDecorationsWidth: const .pixels(0)),
      );
      decorate(1, 1, firstLine: 'open');
      editor.view.render();
      final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) =
          layoutInfo();
      expect(decorationsWidth, lessThan(20));
      PointerPlace at(double x) =>
          editor.view.getPointerPlaceAt(Offset(decorationsLeft + x, 12));
      expect(at(5), PointerPlace.besideText);
      expect(at(6), PointerPlace.onControl);
    });

    test('has the mouse only where it is', () {
      create('a\nb');
      decorate(1, 1, firstLine: 'open');
      editor.view.render();
      final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) =
          layoutInfo();
      // Ten sixteenths of a sign that is 1.4 times as large as the text
      const width = 20 * 1.4 * 10 / 16;
      final start =
          decorationsLeft +
          2 +
          math.max<double>(0, (decorationsWidth - width) / 2);
      PointerPlace at(double x) => editor.view.getPointerPlaceAt(Offset(x, 12));
      expect(at(start - 0.5), PointerPlace.besideText);
      expect(at(start + 0.5), PointerPlace.onControl);
      expect(at(start + width - 0.5), PointerPlace.onControl);
      expect(at(start + width), PointerPlace.besideText);
      expect(
        editor.view.getPointerPlaceAt(Offset(start + 0.5, 36)),
        PointerPlace.besideText,
      );
      // Where something else is, a click folds nothing.
      styles['back'] = const DecorationStyle(background: _kBlue);
      decorate(1, 1, firstLine: 'back');
      decorate(2, 2, firstLine: 'back');
      editor.view.render();
      expect(at(start - 0.5), PointerPlace.elsewhere);
      expect(at(start + 0.5), PointerPlace.onControl);
      expect(
        editor.view.getPointerPlaceAt(Offset(start + 0.5, 36)),
        PointerPlace.elsewhere,
      );
    });

    test('is seen up to where the text begins', () {
      create('a\nb');
      decorate(1, 1, firstLine: 'open');
      editor.view.render();
      final left = layoutInfo().contentLeft.toDouble();
      editor.view.onMouseOver(Offset(left, 12));
      expect(editor.isWaitingForFrame, isFalse);
      editor.view.onMouseOver(Offset(left - 1, 12));
      expect(editor.isWaitingForFrame, isTrue);
    });
  });
}
