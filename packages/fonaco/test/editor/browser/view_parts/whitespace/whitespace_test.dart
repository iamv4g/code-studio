// Upstream: src/vs/editor/test/browser/view/whitespace.test.ts
@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/view/rendering_context.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/whitespace/whitespace.dart';
import 'package:fonaco/src/platform/colors.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/text_canvas.dart';

const _kSpace = 12.0;
const _kLineHeight = 24.0;

/// Characters are 12 pixels wide, and lines 24 high.
void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// How often the layer with the signs asked to be painted.
  var paints = 0;

  void create(
    String text, {
    EditorOptions? options,
    double width = 1000,
    CharWidthReader? readWidths,
  }) {
    final own = editor = TestEditor(
      text,
      width: width,
      readWidths: readWidths,
      options: EditorOptions(
        renderWhitespace: .all,
        renderLineHighlight: .none,
        scrollBeyondLastLine: false,
      ).updatedWith(options ?? EditorOptions()),
      styleOfDecoration: (className) => switch (className) {
        'wide' => const PartStyle(emptyWidth: 24),
        _ => null,
      },
    );
    addTearDown(own.dispose);
    editor.view.backgroundLayer.addListener(() => paints++);
    editor.view.render();
    paints = 0;
  }

  void setOptions(EditorOptions options) =>
      editor.configuration.updateOptions(options);

  void select(List<Selection> selections) =>
      editor.viewModel.setSelections('test', selections);

  void edit(Range range, String text) => editor.model.pushEditOperations(null, [
    SingleEditOperation(range: range, text: text),
  ], (_) => null);

  /// Renders a frame, and gives what is painted.
  SignCanvas draw() {
    editor.view.render();
    final canvas = SignCanvas(
      Canvas(PictureRecorder()),
      editor.theme.getColor(kEditorWhitespaces)!.toUi(),
    );
    final EditorEnvironment(:width, :height) = editor.configuration.environment;
    editor.view.backgroundLayer.paint(canvas, Size(width, height));
    return canvas;
  }

  Offset origin() => Offset(
    (editor.configuration.options.get(.layoutInfo).contentLeft -
            editor.layout.currentScrollLeft)
        .toDouble(),
    -editor.layout.currentScrollTop.toDouble(),
  );

  /// The cells of the signs in each line, counted from the start of the text: that
  /// of a space, and that of a tab as a negative number less one.
  List<List<num>> cells() {
    final canvas = draw();
    final found = [
      for (final it in canvas.dots)
        (it - const Offset(_kSpace / 2, 0), isTab: false),
      for (final it in canvas.arrows) (it, isTab: true),
    ];
    final lines = List.generate(editor.viewModel.lineCount, (_) => <num>[]);
    for (final (place, :isTab) in found) {
      final Offset(:dx, :dy) = place - origin();
      final cell = dx / _kSpace;
      final cellNumber = cell == cell.roundToDouble() ? cell.round() : cell;
      lines[dy ~/ _kLineHeight].add(isTab ? -1 - cellNumber : cellNumber);
    }
    return lines;
  }

  List<int> counts() => [for (final line in cells()) line.length];

  group('WhitespaceOverlay', () {
    test('batches whitespace into one SVG path per line', () {
      // Here all lines are in one call.
      create('${' ' * 1000}\n ', width: 13000);
      final SignCanvas(:dots, :dotPaints) = draw();
      expect((dots.length, dotPaints.length), (1001, 1));
    });

    test('leaves SVGs empty on lines without whitespace', () {
      create('\ntext');
      final SignCanvas(:dotPaints, :arrows, :paragraphs) = draw();
      expect(dotPaints, isEmpty);
      expect(arrows, isEmpty);
      expect(paragraphs, isEmpty);
    });

    test(
      'preserves circle and tab-arrow geometry in separate closed subpaths',
      () {
        create(' \t ');
        final canvas = draw();
        // Upstream has a cell of 10 pixels in a line of 19.
        const scale = _kSpace / 10;
        Offset at(double x, double y) =>
            origin() + Offset(x * scale, _kLineHeight / 2 + (y - 9.5) * scale);
        expect(canvas.dots, [at(5, 9.5), at(45, 9.5)]);
        expect(
          canvas.dotPaints.single.strokeWidth,
          closeTo(2 * 1.43 * scale, 0.01),
        );

        final arrow = canvas.arrowShapes.single;
        const corners = [
          ...[(10.0, 10.21), (18.0, 10.21), (16.4, 11.81), (17.2, 12.61)],
          ...[(20.0, 9.81), (20.0, 9.19), (17.2, 6.39), (16.4, 7.19)],
          ...[(18.0, 8.79), (10.0, 8.79)],
        ];
        final bounds = arrow.getBounds();
        expect((bounds.topLeft - at(10, 6.39)).distance, closeTo(0, 0.02));
        expect((bounds.bottomRight - at(20, 12.61)).distance, closeTo(0, 0.02));
        final expected = Path()
          ..addPolygon([for (final (x, y) in corners) at(x, y)], true);
        for (var y = 6.0; y < 13; y += 0.25) {
          for (var x = 9.9; x < 20.5; x += 0.25) {
            expect(
              arrow.contains(at(x, y)),
              expected.contains(at(x, y)),
              reason: '$x, $y',
            );
          }
        }
      },
    );

    const text = 'a  b\n\ta\tb\na   \n   \na b';
    for (final (mode, expected) in const [
      (RenderWhitespace.all, [2, 2, 3, 3, 1]),
      (RenderWhitespace.boundary, [2, 2, 3, 3, 0]),
      (RenderWhitespace.trailing, [0, 0, 3, 3, 0]),
      (RenderWhitespace.none, [0, 0, 0, 0, 0]),
      (RenderWhitespace.selection, [0, 0, 0, 0, 0]),
    ]) {
      test('respects ${mode.name} whitespace rendering', () {
        create(text, options: EditorOptions(renderWhitespace: mode));
        expect(counts(), expected);
      });
    }

    test('renders only the selected spaces and tabs', () {
      create(text, options: EditorOptions(renderWhitespace: .selection));
      select([const Selection(1, 2, 1, 3), const Selection(2, 1, 2, 2)]);
      expect(cells(), [
        [1],
        [-1],
        ...[<num>[], <num>[], <num>[]],
      ]);
    });

    test('respects stopRenderingLineAfter', () {
      create('    text', options: EditorOptions(stopRenderingLineAfter: 2));
      expect(cells().first, [0, 1]);
    });

    test('reads no decorations from the model', () {
      final own = TestEditor(
        text,
        hasOnlyLines: true,
        options: EditorOptions(renderWhitespace: .all),
      );
      addTearDown(own.dispose);
      own.prepare();
      final overlay = WhitespaceOverlay(own.context);
      addTearDown(overlay.dispose);
      overlay.prepareRender(
        RenderingContext(
          own.layout,
          _WithoutDecorations(
            selections: const [],
            lines: own.layout.getLinesViewportData(),
            whitespaces: const [],
            viewModel: own.viewModel,
          ),
          own.lines,
        ),
      );
      expect(overlay.places, hasLength(5));
    });

    test('leaves font rendering unchanged', () {
      create(
        ' \t ',
        options: EditorOptions(experimentalWhitespaceRendering: .font),
      );
      final SignCanvas(:dots, :arrows, :paragraphs) = draw();
      expect(dots, isEmpty);
      expect(arrows, isEmpty);
      expect(paragraphs, hasLength(3));
    });

    test('does not render an overlay when the legacy renderer is enabled', () {
      create(
        ' \t ',
        options: EditorOptions(experimentalWhitespaceRendering: .off),
      );
      final SignCanvas(:dots, :arrows, :paragraphs) = draw();
      expect([...dots, ...arrows, ...paragraphs], isEmpty);
    });
  });

  group('the signs', () {
    test('follow an edit and its undo in the same picture', () async {
      create('a b\nc d');
      edit(const Range(1, 1, 1, 1), 'x\n ');
      expect(cells(), [
        <num>[],
        [0, 2],
        [1],
      ]);
      await editor.model.undo();
      expect(cells(), [
        [1],
        [1],
      ]);
    });

    test('scroll with the text', () {
      create('a b\n' * 40 + '\t' * 200);
      editor.layout.setScrollPosition(.immediate, scrollTop: 36);
      final lines = cells();
      expect(lines.take(13), [
        <num>[],
        for (var i = 0; i < 11; i++) [1],
        <num>[],
      ]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 800);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 480);
      // The first that is seen in full, or in part at the edge
      final scrolled = editor.layout.currentScrollLeft / _kSpace;
      expect(scrolled, greaterThan(8));
      expect(cells().last.first, -1 - (scrolled / 4).ceil() * 4);
    });

    test('are not painted beside the view', () {
      create('\t ' * 100, width: 300);
      int left() => editor.configuration.options.get(.layoutInfo).contentLeft;
      final SignCanvas(:dots, :arrows) = draw();
      for (final it in [...dots, ...arrows]) {
        expect(it.dx, inInclusiveRange(left(), 300));
      }
      expect(dots, isNotEmpty);
      expect(arrows, isNotEmpty);

      // One that is seen in part is there.
      editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
      final [first, ...] = draw().dots;
      expect(
        first.dx - _kSpace / 2,
        inExclusiveRange(left() - _kSpace, left()),
      );
    });

    test('stand under those of a wrapped line that goes on', () {
      create(
        '  aaa bbb',
        options: EditorOptions(
          wordWrap: .wordWrapColumn,
          wordWrapColumn: 7,
          wrappingIndent: .same,
          renderWhitespace: .all,
        ),
      );
      // The indentation of the second line is only shown.
      expect(cells(), [
        [0, 1, 5],
        <num>[],
      ]);
    });

    test('of injected texts are there too', () {
      create('ab');
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 2, 1, 2),
          options: ModelDecorationOptions(
            description: 'test',
            showIfCollapsed: true,
            after: const InjectedTextOptions(content: ' x'),
          ),
        ),
      ]);
      expect(cells(), [
        [1],
      ]);
    });

    test('move when something in front of them gets a width', () {
      create('a b');
      expect(cells(), [
        [1],
      ]);
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 1),
          options: ModelDecorationOptions(
            description: 'test',
            beforeContentClassName: 'wide',
            showIfCollapsed: true,
          ),
        ),
      ]);
      expect(cells(), [
        [3],
      ]);
    });

    test('stand in their own cells in a text from right to left', () {
      create('ab \u05d0\u05d1 \u05d2\td');
      // The space among the letters is the second cell of theirs from the left.
      expect(cells().single, [2, 4, -1 - 7]);
    });

    test('of a line from right to left follow its right side', () {
      create('\u05d0 \u05d1\n');
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(1, 1, 1, 4),
          options: ModelDecorationOptions(
            description: 'test',
            textDirection: .rtl,
          ),
        ),
      ]);
      double leftOf() => draw().dots.single.dx - origin().dx - _kSpace / 2;
      double right() => editor.view.lines
          .visibleRangeForPosition(const Position(1, 1))!
          .originalLeft;
      final place = leftOf();
      final before = right();
      expect(place, before - 2 * _kSpace);
      edit(const Range(2, 1, 2, 1), 'x' * 80);
      editor.view.render();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 1000);
      final now = leftOf();
      expect(right(), greaterThan(before));
      expect(now, right() - 2 * _kSpace);
    });

    test('come and go with the selection', () {
      create('a b c', options: EditorOptions(renderWhitespace: .selection));
      expect(cells().single, isEmpty);
      select([const Selection(1, 1, 1, 4)]);
      expect(cells().single, [1]);
      select([const Selection(1, 1, 1, 5)]);
      expect(cells().single, [1, 3]);
      select([const Selection(1, 5, 1, 5)]);
      expect(cells().single, isEmpty);
    });

    test('are in all selections of a line, in whichever order they came', () {
      create('a b c d', options: EditorOptions(renderWhitespace: .selection));
      const left = Selection(1, 1, 1, 4), right = Selection(1, 5, 1, 8);
      select([right, left]);
      expect(cells().single, [1, 5]);
      select([left, right]);
      expect(cells().single, [1, 5]);
    });

    test('change with the options', () {
      create(' a b ', options: EditorOptions(renderWhitespace: .none));
      expect(cells().single, isEmpty);
      setOptions(EditorOptions(renderWhitespace: .all));
      expect(cells().single, [0, 2, 4]);
      setOptions(EditorOptions(renderWhitespace: .trailing));
      expect(cells().single, [4]);
      setOptions(EditorOptions(stopRenderingLineAfter: 3));
      expect(cells().single, isEmpty);
      setOptions(EditorOptions(stopRenderingLineAfter: -1));
      expect(cells().single, [4]);
      setOptions(EditorOptions(experimentalWhitespaceRendering: .off));
      expect(cells().single, isEmpty);
    });

    test('of a font are characters, in the middle of their line', () {
      create(
        'a \tb',
        options: EditorOptions(experimentalWhitespaceRendering: .font),
      );
      List<(String, double)> labels() {
        final canvas = draw();
        final texts = textsOf(editor.view.whitespace.texts);
        return [
          for (final (paragraph, offset) in canvas.paragraphs)
            (texts[paragraph]!, (offset.dx - origin().dx) / _kSpace),
        ];
      }

      expect(labels(), [('\u00b7', 1.0), ('\uffeb', 2.0)]);
      final [(_, Offset(dy: before)), ...] = draw().paragraphs;
      setOptions(EditorOptions(lineHeight: 48));
      final [(_, Offset(dy: after)), ...] = draw().paragraphs;
      expect(after - before, 12);
      setOptions(EditorOptions(fontSize: 40));
      expect(labels(), [('\u00b7', 2.0), ('\uffeb', 4.0)]);
    });

    test('of a font have a wide arrow where the small one does not fit', () {
      create(
        '\t',
        options: EditorOptions(experimentalWhitespaceRendering: .font),
        readWidths: (font, requests) => [
          for (final (i, width) in readCharWidths(font, requests).indexed)
            requests[i].text == '\uffeb' ? 20 : width,
        ],
      );
      draw();
      expect(editor.view.whitespace.texts.values, ['\u2192']);
    });

    test('of tabs come without a dot', () {
      create('\t');
      final SignCanvas(:dotPaints, :arrows) = draw();
      expect((dotPaints.length, arrows.length), (0, 1));
    });

    test('have the color of the theme', () {
      create('a b');
      editor
        ..view.render()
        ..changeTheme(
          .dark,
          colors: const {'editorWhitespace.foreground': '#ff0000'},
        );
      final SignCanvas(:dots, :dotPaints) = draw();
      expect(dots, hasLength(1));
      expect(dotPaints.single.color.toARGB32(), 0xFFFF0000);
      expect(dotPaints.single.strokeCap, StrokeCap.round);
      expect(paints, greaterThan(0));
    });

    test('of a font have the color of the theme too', () async {
      create(
        'a b\t',
        options: EditorOptions(experimentalWhitespaceRendering: .font),
      );
      editor
        ..changeTheme(
          .dark,
          colors: const {
            'editor.background': '#000000',
            'editorWhitespace.foreground': '#ff0000',
          },
        )
        ..view.render();
      final recorder = PictureRecorder();
      const size = Size(300, _kLineHeight);
      editor.view.backgroundLayer.paint(Canvas(recorder), size);
      final picture = await TestPicture.of(recorder, size);
      final colors = {
        for (var x = 0; x < 300; x++)
          for (var y = 0; y < _kLineHeight; y++)
            if (picture.colorAt(x, y) case Color(:final r, :final g, :final b)
                when r + g + b > 0)
              (g, b),
      };
      expect(colors, {(0.0, 0.0)});
    });

    test('of a long line are there wherever it is scrolled to', () {
      // With a character that is not ASCII, so that its parts are laid out.
      for (final word in ['ab ', '漢 ', 'a\t']) {
        create(word * 1000, width: 400);
        final all = [
          for (final offset
              in editor.view.lines.getLineInput(1)!.findWhitespace(.all))
            editor.view.getOffsetForColumn(Position(1, offset + 1))!,
        ];
        final SignCanvas(:dots, :arrows) = draw();
        expect(dots.length + arrows.length, inInclusiveRange(4, 20));
        for (final left in <double>[0, 5, 13, 4000, 4007, 9000, 100000, 1]) {
          editor.layout.setScrollPosition(.immediate, scrollLeft: left);
          final canvas = draw();
          final EditorLayoutInfo(:contentLeft, :contentWidth) =
              editor.view.layoutInfo;
          final scrolled = editor.layout.currentScrollLeft;
          expect(scrolled, left == 100000 ? greaterThan(20000) : left);
          expect(
            [
              for (final it in canvas.dots) it.dx - _kSpace / 2,
              for (final it in canvas.arrows) it.dx,
            ],
            [
              for (final it in all)
                if (it - scrolled < contentWidth && it - scrolled > -_kSpace)
                  it - scrolled + contentLeft,
            ],
            reason: '$word at $left',
          );
        }
      }
    });
  });

  group('what it hears of', () {
    late TestEditor alone;
    late WhitespaceOverlay overlay;

    void createAlone(RenderWhitespace mode) {
      final own = alone = TestEditor(
        List.filled(100, 'a b').join('\n'),
        hasOnlyLines: true,
        options: EditorOptions(renderWhitespace: mode),
      );
      addTearDown(own.dispose);
      overlay = WhitespaceOverlay(own.context);
      addTearDown(overlay.dispose);
    }

    bool isHeard(ViewEvent event) {
      overlay
        ..onDidRender()
        ..handleEvents([event]);
      return overlay.shouldRender;
    }

    test('is what can change the signs or their places', () {
      const cursor = ViewCursorStateChangedEvent(
        selections: [],
        modelSelections: [],
        reason: .notSet,
      );
      const decorations = ViewDecorationsChangedEvent(
        affectsMinimap: false,
        affectsOverviewRuler: false,
        affectsGlyphMargin: false,
        affectsLineNumber: false,
      );
      for (final mode in RenderWhitespace.values) {
        createAlone(mode);
        for (final (event, expected) in [
          (decorations, true),
          (const ViewLinesChangedEvent(fromLineNumber: 1, count: 1), true),
          (const ViewTokensColorsChangedEvent(), true),
          (const ViewZonesChangedEvent(), true),
          (const ViewFlushedEvent(), true),
          (cursor, mode == .selection),
          (const ViewFocusChangedEvent(isFocused: true), false),
          (const ViewLanguageConfigurationEvent(), false),
          // Before the first picture
          (
            const ViewTokensChangedEvent([
              (fromLineNumber: 1, toLineNumber: 1),
            ]),
            false,
          ),
        ]) {
          expect(isHeard(event), expected, reason: '$mode, $event');
        }
      }
    });

    test('is of the tokens only in lines in view', () {
      createAlone(.all);
      // Lines 21 to 30
      alone.layout.setScrollPosition(.immediate, scrollTop: 480);
      alone
        ..prepare()
        ..prepareParts([overlay]);
      for (final (from, to, expected) in const [
        (1, 20, false),
        (1, 21, true),
        (30, 100, true),
        (32, 100, false),
      ]) {
        expect(
          isHeard(
            ViewTokensChangedEvent([(fromLineNumber: from, toLineNumber: to)]),
          ),
          expected,
          reason: '$from to $to',
        );
      }
    });
  });

  group('the work', () {
    int reads() => editor.view.whitespace.readLineCount;

    test('a letter looks through its line only', () {
      create('a b\n' * 8);
      final before = reads();
      edit(const Range(3, 1, 3, 1), 'x');
      editor.view.render();
      expect(reads() - before, 1);
    });

    test('a line that comes into view is the only one looked through', () {
      create('a b\n' * 40);
      final before = reads();
      editor.layout.setScrollPosition(.immediate, scrollTop: 24);
      editor.view.render();
      expect(reads() - before, 1);
    });

    test('of a long line only what is in view is laid out', () {
      create('漢 ab cd ' * 1000);
      final text = editor.view.lines.getLine(1)!.text!;
      expect(editor.view.whitespace.places, isNotEmpty);
      expect(text.laidOut.length, lessThan(3));
      // Its width is not known yet, and nothing can be scrolled to behind it.
      editor.layout.maxLineWidth = 90000;
      editor.view.render();
      final before = reads();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 60000);
      editor.view.render();
      expect(editor.layout.currentScrollLeft, 60000);
      expect(reads() - before, 1);
      // What is left of it had to be measured, and is let go when it is painted.
      editor.view.textLayer.paint(
        Canvas(PictureRecorder()),
        const Size(1000, 100),
      );
      editor.layout.setScrollPosition(.immediate, scrollLeft: 60200);
      editor.view.render();
      expect(text.laidOut.length, lessThan(6));

      // Short lines have all of theirs.
      create('a b\n${'x' * 150}');
      final beforeShort = reads();
      final placesBefore = editor.view.whitespace.places;
      editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
      editor.view.render();
      expect(editor.layout.currentScrollLeft, 100);
      expect(reads() - beforeShort, 0);
      expect(editor.view.whitespace.places, same(placesBefore));
    });

    test('a selection looks through the lines where it changes', () {
      create('a b\n' * 9, options: EditorOptions(renderWhitespace: .selection));
      select([const Selection(1, 1, 5, 2)]);
      editor.view.render();
      final before = reads();
      select([const Selection(1, 1, 6, 2)]);
      editor.view.render();
      // The line where it ended, and the one where it ends.
      expect(reads() - before, 2);
    });

    test('without a sign nothing is looked through and nothing painted', () {
      create('a b\n' * 9, options: EditorOptions(renderWhitespace: .selection));
      expect(reads(), 0);
      edit(const Range(3, 1, 3, 1), 'x');
      editor.view.render();
      expect((reads(), paints), (0, 0));

      // Also not for a line without a space
      create('abc', options: EditorOptions(renderWhitespace: .all));
      edit(const Range(1, 1, 1, 1), 'x');
      editor.view.render();
      expect(paints, 0);
    });

    test('a letter behind the signs of its line does not paint them', () {
      create('a b\nabcdefghij');
      draw();
      edit(const Range(1, 4, 1, 4), 'c');
      editor.view.render();
      expect(paints, 0);
      edit(const Range(1, 1, 1, 1), 'c');
      editor.view.render();
      expect(paints, 1);
    });

    test('nothing is looked through when no sign is wanted', () {
      create('a b', options: EditorOptions(renderWhitespace: .none));
      expect(reads(), 0);
    });

    test('the layer is painted once more when the last sign has gone', () {
      create('a b');
      draw();
      edit(const Range(1, 2, 1, 3), '');
      expect(cells().single, isEmpty);
      expect(paints, 1);
      edit(const Range(1, 2, 1, 2), 'x');
      editor.view.render();
      expect(paints, 1);
    });

    test('keeps nothing of lines that are out of view', () {
      create('a b\n' * 100);
      for (var top = 0; top < 1000; top += 100) {
        editor.layout.setScrollPosition(.immediate, scrollTop: top.toDouble());
        editor.view.render();
      }
      expect(editor.view.whitespace.places.length, lessThan(13));
      expect(editor.view.whitespace.keptLineCount, lessThan(13));
    });
  });
}

class _WithoutDecorations({
  required super.selections,
  required super.lines,
  required super.whitespaces,
  required super.viewModel,
}) extends ViewportData {
  @override
  List<Never> getDecorationsInViewport() =>
      throw StateError('Decorations are read.');

  @override
  ViewLineRenderingData getViewLineRenderingData(int lineNumber) =>
      throw StateError('The line is read with its decorations.');
}
