@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decorations.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';

const _kRed = Color(0xFFFF0000);
const _kGreen = Color(0xFF00FF00);
const _kBlue = Color(0xFF0000FF);

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;

  /// What was painted last. As on the screen, it stays until the layer asks to be
  /// painted again.
  TestPicture? picture;
  late Map<String, DecorationStyle> styles;

  var isBroken = false;
  setUp(() => isBroken = false);

  /// The classes whose look was asked for.
  final asked = <String>[];
  setUp(asked.clear);
  setUp(
    () => styles = {
      'red': const DecorationStyle(background: _kRed),
      'blue': const DecorationStyle(background: _kBlue),
      'findMatch': const DecorationStyle(background: _kRed),
      'framed': const DecorationStyle.bordered(DecorationLine(_kGreen)),
    },
  );

  void create(
    String text, {
    EditorOptions? options,
    double pixelRatio = 2,
    CharWidthReader? readWidths,
  }) {
    final own = editor = TestEditor(
      text,
      pixelRatio: pixelRatio,
      readWidths: readWidths,
      options: EditorOptions(
        renderLineHighlight: .none,
        scrollBeyondLastLine: false,
      ).updatedWith(options ?? EditorOptions()),
      styleOfDecoration: (className) => switch (className) {
        'wide' => const PartStyle(emptyWidth: 50),
        'narrow' => const PartStyle(emptyWidth: 4),
        'broken' when isBroken => throw StateError('broken'),
        _ => null,
      },
      boxStyleOfDecoration: (className) {
        asked.add(className);
        return className == 'wrong'
            ? throw StateError('wrong')
            : styles[className];
      },
    );
    addTearDown(own.dispose);
    picture = null;
    editor.view.backgroundLayer.addListener(() => picture = null);
  }

  int left() => editor.configuration.options.get(.layoutInfo).contentLeft;

  ModelDeltaDecoration decoration(
    Range range,
    String className, {
    bool isWholeLine = false,
    bool showIfCollapsed = false,
    bool fillsLine = false,
    int zIndex = 0,
  }) => ModelDeltaDecoration(
    range: range,
    options: ModelDecorationOptions(
      description: 'test',
      className: className,
      isWholeLine: isWholeLine,
      showIfCollapsed: showIfCollapsed,
      shouldFillLineOnLineBreak: fillsLine,
      zIndex: zIndex,
    ),
  );

  List<String> decorate(List<ModelDeltaDecoration> decorations) =>
      editor.model.deltaDecorations([], decorations);

  /// The colors in the middle of a line of the view, each with where it begins
  /// and ends from the start of the text. `end` stands for the edge of the view.
  Future<List<(int, int, Color)>> row(int lineNumber, {int offset = 12}) async {
    editor.view.render();
    final shown = picture ??= await editor.drawLayer(
      editor.view.backgroundLayer,
    );
    final EditorLayoutInfo(:contentLeft, :contentWidth) = editor
        .configuration
        .options
        .get(.layoutInfo);
    final y =
        editor.layout.getVerticalOffsetForLineNumber(lineNumber) -
        editor.layout.currentScrollTop +
        offset;
    final background = shown.colorAt(0, 0);
    final result = <(int, int, Color)>[];
    for (var x = 0; x < contentWidth; x++) {
      final color = shown.colorAt(contentLeft + x, y.toInt());
      if (color == background) {
        continue;
      }
      if (result.lastOrNull case (final start, final end, final last)
          when end == x && last == color) {
        result.last = (start, x + 1, color);
      } else {
        result.add((x, x + 1, color));
      }
    }
    return result;
  }

  ModelDeltaDecoration before(Range range, String className) =>
      ModelDeltaDecoration(
        range: range,
        options: ModelDecorationOptions(
          description: 'test',
          beforeContentClassName: className,
          showIfCollapsed: true,
        ),
      );

  List<Object> collectErrors() {
    final errors = <Object>[];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    return errors;
  }

  int width() => editor.configuration.options.get(.layoutInfo).contentWidth;

  group('DecorationsOverlay', () {
    test('is behind the characters of a range', () async {
      create('abcd\nabcd\nabcd');
      decorate([decoration(const Range(1, 3, 3, 2), 'red')]);
      expect(await row(1), [(24, 48, _kRed)]);
      expect(await row(2), [(0, 48, _kRed)]);
      expect(await row(3), [(0, 12, _kRed)]);
      expect(await row(1, offset: 0), [(24, 48, _kRed)]);
      expect(await row(3, offset: 23), [(0, 12, _kRed)]);
    });

    test('is nothing without a class that has a look', () async {
      create('abcd');
      decorate([decoration(const Range(1, 1, 1, 5), 'other')]);
      expect(await row(1), isEmpty);
      // Of several classes each adds something.
      decorate([decoration(const Range(1, 1, 1, 5), 'other red framed')]);
      expect(await row(1), [
        (0, 1, _kGreen),
        (1, 47, _kRed),
        (47, 48, _kGreen),
      ]);
    });

    test('takes whole lines', () async {
      create('abcd\n\nabcd');
      decorate([
        decoration(const Range(1, 3, 2, 1), 'red', isWholeLine: true),
        decoration(const Range(1, 2, 1, 3), 'blue'),
      ]);
      // Behind the others, whatever their names are.
      expect(await row(1), [
        (0, 12, _kRed),
        (12, 24, _kBlue),
        (24, width(), _kRed),
      ]);
      expect(await row(2), [(0, width(), _kRed)]);
      expect(await row(3), isEmpty);
    });

    test('lies in the order of zIndex, then of the names', () async {
      create('abcdef');
      final ids = decorate([
        decoration(const Range(1, 1, 1, 5), 'red'),
        decoration(const Range(1, 3, 1, 7), 'blue'),
      ]);
      expect(await row(1), [(0, 48, _kRed), (48, 72, _kBlue)]);
      editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 1, 1, 5), 'red'),
        decoration(const Range(1, 3, 1, 7), 'blue', zIndex: 1),
      ]);
      expect(await row(1), [(0, 24, _kRed), (24, 72, _kBlue)]);
    });

    test('is one with another of its class that it touches', () async {
      create('abcdefgh');
      final ids = decorate([
        decoration(const Range(1, 4, 1, 6), 'framed'),
        decoration(const Range(1, 2, 1, 4), 'framed'),
        decoration(const Range(1, 7, 1, 8), 'framed'),
      ]);
      const single = [
        (12, 13, _kGreen),
        (59, 60, _kGreen),
        (72, 73, _kGreen),
        (83, 84, _kGreen),
      ];
      expect(await row(1), single);
      // Not if only one of them is seen when it is empty.
      editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 4, 1, 6), 'framed', showIfCollapsed: true),
        decoration(const Range(1, 2, 1, 4), 'framed'),
      ]);
      expect(await row(1), hasLength(3));
    });

    test('is one also with those that come after in the model', () async {
      create('abcdefgh');
      // Those with a mark in the overview ruler come behind all others.
      editor.model.deltaDecorations([], [
        decoration(const Range(1, 1, 1, 3), 'framed'),
        decoration(const Range(1, 5, 1, 7), 'framed'),
        ModelDeltaDecoration(
          range: const Range(1, 3, 1, 5),
          options: ModelDecorationOptions(
            description: 'test',
            className: 'framed',
            overviewRuler: ModelDecorationOverviewRulerOptions(
              color: FixedDecorationColor(.fromHex('#ff0000')),
            ),
          ),
        ),
      ]);
      expect(await row(1), [(0, 1, _kGreen), (71, 72, _kGreen)]);
    });

    test('is apart from another if one without a look is between', () async {
      create('abcdefgh');
      final frames = [
        decoration(const Range(1, 2, 1, 4), 'framed'),
        decoration(const Range(1, 4, 1, 6), 'framed', zIndex: 1),
      ];
      final ids = decorate(frames);
      expect(await row(1), [(12, 13, _kGreen), (59, 60, _kGreen)]);
      editor.model.deltaDecorations(ids, [
        ...frames,
        decoration(const Range(1, 7, 1, 8), 'unknown'),
      ]);
      expect(await row(1), [
        (12, 13, _kGreen),
        (35, 37, _kGreen),
        (59, 60, _kGreen),
      ]);
    });

    test('fills a line if the first one wants that', () async {
      create('ab\nab\nab');
      Future<List<(int, int, Color)>> second(List<bool> fills) async {
        final ids = decorate([
          decoration(const Range(1, 1, 1, 3), 'red', fillsLine: fills[0]),
          decoration(const Range(1, 3, 3, 2), 'red', fillsLine: fills[1]),
        ]);
        expect(await row(3), [(0, 12, _kRed)]);
        final result = await row(2);
        editor.model.deltaDecorations(ids, []);
        return result;
      }

      expect(await second([false, false]), [(0, 24, _kRed)]);
      expect(await second([false, true]), [(0, 24, _kRed)]);
      expect(await second([true, false]), [(0, width(), _kRed)]);
      // From where it begins
      decorate([decoration(const Range(1, 2, 2, 1), 'red', fillsLine: true)]);
      expect(await row(1), [(12, width(), _kRed)]);
    });

    test('has the end of a line only for matches of a search', () async {
      create('ab\nab');
      final ids = decorate([decoration(const Range(1, 2, 2, 2), 'findMatch')]);
      expect(await row(1), [(12, 36, _kRed)]);
      expect(await row(2), [(0, 12, _kRed)]);
      // The class has to be the only one.
      editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 2, 2, 2), 'findMatch other'),
      ]);
      expect(await row(1), [(12, 24, _kRed)]);
    });

    test(
      'fills a line as the first of those at the same place wants',
      () async {
        create('ab\nab');
        for (final fills in const [true, false]) {
          final ids = decorate([
            decoration(const Range(1, 1, 2, 2), 'red', fillsLine: fills),
            decoration(const Range(1, 1, 2, 2), 'red', fillsLine: !fills),
          ]);
          expect(await row(1), [(0, fills ? width() : 24, _kRed)]);
          editor.model.deltaDecorations(ids, []);
        }
      },
    );

    test('has several pieces where the text runs both ways', () async {
      create('ab \u05d0\u05d1\u05d2 cd\nab');
      final ids = decorate([
        decoration(const Range(1, 2, 1, 5), 'red', showIfCollapsed: true),
      ]);
      final pieces = await row(1);
      expect(pieces, hasLength(2));
      expect(pieces.first, (12, 36, _kRed));
      // Neither is widened, nor does one fill the line.
      final (from, to, _) = pieces.last;
      editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 5, 2, 2), 'red', fillsLine: true),
      ]);
      expect((await row(1)).last.$2, lessThan(width()));
      expect(to - from, lessThan(20));
      // However many there are
      decorate([
        for (var i = 0; i < 200; i++)
          decoration(const Range(1, 1, 2, 2), 'red', fillsLine: i == 0),
      ]);
      expect(await row(1), [(0, width(), _kRed)]);
    });

    test('is widened around its middle', () async {
      // As if most characters were wider than those of the text
      create(
        'abcd',
        readWidths: (font, requests) => [
          for (final (i, width) in readCharWidths(font, requests).indexed)
            requests[i].text == 'n' ? 20 : width,
        ],
      );
      decorate([
        decoration(const Range(1, 3, 1, 4), 'red', showIfCollapsed: true),
      ]);
      expect(await row(1), [(20, 40, _kRed)]);
    });

    test('is widened to whole pixels', () async {
      // Whose characters are 8.4 pixels wide
      create('abcd', options: EditorOptions(fontSize: 14));
      decorate([
        decoration(const Range(1, 3, 1, 3), 'red', showIfCollapsed: true),
      ]);
      expect(await row(1), [(13, 21, _kRed)]);
    });

    test('is not widened in several pieces', () async {
      create(
        'ab \u05d0\u05d1\u05d2 cd',
        readWidths: (font, requests) => [
          for (final (i, width) in readCharWidths(font, requests).indexed)
            requests[i].text == 'n' ? 60 : width,
        ],
      );
      decorate([decoration(const Range(1, 2, 1, 5), 'red')]);
      final pieces = await row(1);
      expect(pieces, hasLength(2));
      decorate([
        decoration(const Range(1, 2, 1, 5), 'red', showIfCollapsed: true),
      ]);
      expect(await row(1), pieces);
    });

    test('is not widened when it is as wide as a character', () async {
      // Whose middle is between two pixels
      create('abcd', options: EditorOptions(fontSize: 15));
      decorate([
        decoration(const Range(1, 3, 1, 4), 'red', showIfCollapsed: true),
      ]);
      expect(await row(1), [(18, 27, _kRed)]);
    });

    test('has whole pixels of the screen as edges', () async {
      // A line is 24.67 pixels high there, or begins between two pixels.
      create(
        'ab\nab\nab\n${'x' * 100}',
        options: EditorOptions(fontSize: 15),
        pixelRatio: 1.5,
      );
      editor.view.render();
      decorate([decoration(const Range(1, 1, 3, 2), 'red')]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 1, scrollLeft: 1);
      expect(editor.layout.currentScrollLeft, 1);
      editor.view.render();
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(1.5);
      editor.view.backgroundLayer.paint(canvas, const Size(400, 240));
      final image = await recorder.endRecording().toImage(600, 360);
      final bytes = (await image.toByteData())!;
      final colors = {
        for (var i = 0; i < 600 * 360; i++) bytes.getUint32(i * 4),
      };
      // The background and the red
      expect(colors, hasLength(2));
    });

    test('can be seen where it is empty', () async {
      create('abcdef\nab\n\nab');
      final ids = decorate([decoration(const Range(1, 3, 1, 3), 'red')]);
      expect(await row(1), isEmpty);
      editor.model.deltaDecorations(ids, [
        // The middle is between both characters.
        decoration(const Range(1, 3, 1, 3), 'red', showIfCollapsed: true),
        // Never before the line
        decoration(const Range(3, 1, 3, 1), 'red', showIfCollapsed: true),
        // Wide enough
        decoration(const Range(1, 5, 1, 6), 'red', showIfCollapsed: true),
      ]);
      expect(await row(1), [(18, 30, _kRed), (48, 60, _kRed)]);
      expect(await row(3), [(0, 12, _kRed)]);
    });

    test('that is seen when empty ends with a line', () async {
      create('ab\nab\nab');
      final ids = decorate([
        decoration(const Range(1, 2, 3, 1), 'red', showIfCollapsed: true),
      ]);
      expect(await row(2), [(0, 24, _kRed)]);
      expect(await row(3), isEmpty);
      editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 2, 3, 1), 'framed'),
      ]);
      // Its lines are seen without a character between them.
      expect(await row(3), [(0, 2, _kGreen)]);
    });

    test('that is seen when empty keeps the end of the line before', () async {
      create('ab\nabcd\nab');
      decorate([
        decoration(const Range(1, 3, 3, 1), 'red', showIfCollapsed: true),
      ]);
      expect(await row(2), [(0, 48, _kRed)]);
      expect(await row(3), isEmpty);
    });

    test('is in each part of a wrapped line', () async {
      create('${'x' * 40}\nab', options: EditorOptions(wordWrap: .on));
      final columns = editor.viewModel.getLineMaxColumn(1) - 1;
      decorate([decoration(const Range(1, 2, 2, 2), 'red', isWholeLine: true)]);
      final last = editor.viewModel.lineCount;
      expect(last, greaterThan(2));
      for (var i = 1; i <= last; i++) {
        expect(await row(i), [(0, width(), _kRed)]);
      }
      expect(columns, lessThan(40));
    });

    test('is not where a long line is cut', () async {
      create('x' * 30, options: EditorOptions(stopRenderingLineAfter: 2));
      editor.view.render();
      // As far as to the end of the button that is there instead
      editor.layout.setScrollPosition(.immediate, scrollLeft: 100);
      expect(editor.layout.currentScrollLeft, greaterThan(0));
      styles['wide'] = const DecorationStyle(background: _kRed, minWidth: 6);
      for (final className in const ['red', 'framed', 'wide']) {
        decorate([decoration(const Range(1, 20, 1, 25), className)]);
        expect(await row(1), isEmpty);
      }
    });

    test('goes with the text', () async {
      create(List.filled(50, 'x' * 100).join('\n'));
      decorate([
        decoration(const Range(20, 11, 20, 12), 'red'),
        decoration(const Range(21, 1, 21, 1), 'blue', isWholeLine: true),
      ]);
      expect(await row(1), isEmpty);
      editor.layout.setScrollPosition(
        .immediate,
        scrollTop: 18 * 24,
        scrollLeft: 60,
      );
      expect(await row(20), [(60, 72, _kRed)]);
      expect(await row(21), [(0, width(), _kBlue)]);
      // Never beside the text
      editor.layout.setScrollPosition(.immediate, scrollLeft: 125);
      expect(await row(20), [(0, 7, _kRed)]);
    });

    test('is above what is selected', () async {
      create('abcd');
      editor.viewModel.setSelections('test', const [Selection(1, 1, 1, 5)]);
      decorate([decoration(const Range(1, 2, 1, 3), 'red')]);
      final [(_, _, selected), decorated, _] = await row(1);
      expect(decorated, (12, 24, _kRed));
      expect(selected, isNot(_kRed));
    });

    test('is painted again only when it looks different', () async {
      create(List.filled(100, 'abcd').join('\n'));
      decorate([decoration(const Range(3, 2, 3, 4), 'red')]);
      expect(await row(3), [(12, 36, _kRed)]);
      var paints = 0;
      editor.view.backgroundLayer.addListener(() => paints++);
      bool isPaintedAfter(void Function() act) {
        paints = 0;
        act();
        editor.view.render();
        return paints > 0;
      }

      void insert(int lineNumber, int column) => editor.model.applyEdits([
        SingleEditOperation(
          range: Range(lineNumber, column, lineNumber, column),
          text: 'x',
        ),
      ]);
      expect(isPaintedAfter(() => insert(2, 1)), isFalse);
      expect(isPaintedAfter(() => insert(3, 5)), isFalse);
      // It is out of view.
      expect(
        isPaintedAfter(
          () => decorate([decoration(const Range(90, 1, 90, 2), 'red')]),
        ),
        isFalse,
      );
      expect(isPaintedAfter(() => insert(3, 1)), isTrue);
      expect(await row(3), [(24, 48, _kRed)]);
      expect(
        isPaintedAfter(
          () => editor.model.deltaDecorations([], [
            before(const Range(3, 1, 3, 1), 'wide'),
          ]),
        ),
        isTrue,
      );
      expect(await row(3), [(74, 98, _kRed)]);
      expect(
        isPaintedAfter(
          () => editor.layout.setScrollPosition(.immediate, scrollTop: 1),
        ),
        isTrue,
      );
      // Another look, which comes with a theme
      styles['red'] = const DecorationStyle(background: _kGreen);
      expect(isPaintedAfter(() => editor.changeTheme(.dark)), isTrue);
      expect(await row(3), [(74, 98, _kGreen)]);
      expect(isPaintedAfter(() {}), isFalse);
      expect(left(), greaterThan(0));
    });

    test('knows what concerns it', () {
      final alone = TestEditor('abcd', hasOnlyLines: true);
      addTearDown(alone.dispose);
      final overlay = DecorationsOverlay(alone.context, styleOf: null);
      addTearDown(overlay.dispose);
      const decorations = ViewDecorationsChangedEvent(
        affectsMinimap: false,
        affectsOverviewRuler: false,
        affectsGlyphMargin: false,
        affectsLineNumber: false,
      );
      for (final (event, expected) in const [
        (decorations, true),
        (ViewLinesChangedEvent(fromLineNumber: 1, count: 1), true),
        // It has nothing that could move.
        (ViewTokensChangedEvent([(fromLineNumber: 1, toLineNumber: 1)]), false),
        (ViewTokensColorsChangedEvent(), true),
        (ViewZonesChangedEvent(), true),
        (ViewFlushedEvent(), true),
        (ViewFocusChangedEvent(isFocused: true), false),
        (ViewLanguageConfigurationEvent(), false),
      ]) {
        overlay
          ..onDidRender()
          ..handleEvents([event]);
        expect(overlay.shouldRender, expected, reason: '$event');
      }
    });

    test('can have another look without the focus', () async {
      styles['red'] = const DecorationStyle(
        background: _kRed,
        withoutFocus: DecorationStyle(background: _kGreen),
      );
      create('abcd\nabcd');
      decorate([
        decoration(const Range(1, 1, 1, 3), 'red'),
        decoration(const Range(2, 1, 2, 2), 'blue'),
      ]);
      for (final hasFocus in [true, false, true]) {
        editor.viewModel.hasFocus = hasFocus;
        expect(await row(1), [(0, 24, hasFocus ? _kRed : _kGreen)]);
        expect(await row(2), [(0, 12, _kBlue)]);
      }
    });

    test('hears of the focus only if a look depends on it', () {
      final alone = TestEditor('abcd', hasOnlyLines: true);
      addTearDown(alone.dispose);
      final overlay = DecorationsOverlay(
        alone.context,
        styleOf: (className) => DecorationStyle(
          background: _kRed,
          withoutFocus: className == 'red' ? const DecorationStyle() : null,
        ),
      );
      addTearDown(overlay.dispose);
      var ids = const <String>[];
      for (final (className, expected) in const [
        ('blue', false),
        ('red', true),
        ('blue', false),
      ]) {
        ids = alone.model.deltaDecorations(ids, [
          decoration(const Range(1, 1, 1, 3), className),
        ]);
        alone
          ..prepare()
          ..prepareParts([overlay]);
        overlay
          ..onDidRender()
          ..handleEvents([const ViewFocusChangedEvent(isFocused: true)]);
        expect(overlay.shouldRender, expected, reason: className);
      }
    });

    test('hears of the tokens only in lines in view', () {
      final alone = TestEditor(
        List.filled(100, 'abcd').join('\n'),
        hasOnlyLines: true,
      );
      addTearDown(alone.dispose);
      final overlay = DecorationsOverlay(
        alone.context,
        styleOf: (_) => const DecorationStyle(background: _kRed),
      );
      addTearDown(overlay.dispose);
      final ids = alone.model.deltaDecorations([], [
        decoration(const Range(25, 1, 25, 3), 'red'),
      ]);
      // Lines 21 to 30
      alone.layout.setScrollPosition(.immediate, scrollTop: 480);
      for (final (from, to, expected) in [
        (1, 20, false),
        (1, 21, true),
        (25, 25, true),
        (30, 100, true),
        (32, 100, false),
      ]) {
        alone
          ..prepare()
          ..prepareParts([overlay]);
        overlay.handleEvents([
          ViewTokensChangedEvent([(fromLineNumber: from, toLineNumber: to)]),
        ]);
        expect(overlay.shouldRender, expected, reason: '$from to $to');
      }
      // Nor when it has nothing there
      alone.model.deltaDecorations(ids, []);
      alone
        ..prepare()
        ..prepareParts([overlay]);
      overlay.handleEvents([
        const ViewTokensChangedEvent([(fromLineNumber: 25, toLineNumber: 25)]),
      ]);
      expect(overlay.shouldRender, isFalse);
    });

    test('goes with its line when the text moves by whole lines', () async {
      create(List.filled(60, 'abcd').join('\n'));
      editor.layout.setScrollPosition(.immediate, scrollTop: 240);
      decorate([
        decoration(const Range(14, 2, 14, 4), 'red'),
        decoration(const Range(15, 2, 15, 4), 'red'),
      ]);
      expect(await row(14), [(12, 36, _kRed)]);
      // Above the view, and no event says that the lines have moved.
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: const Range(2, 1, 2, 1),
          options: ModelDecorationOptions(description: 'test', lineHeight: 3),
        ),
      ]);
      expect(editor.layout.getVerticalOffsetForLineNumber(14), 15 * 24);
      expect(await row(12), isEmpty);
      expect(await row(13), isEmpty);
      expect(await row(14), [(12, 36, _kRed)]);
      expect(await row(15), [(12, 36, _kRed)]);
    });

    test('finds its boxes only when they can be others', () async {
      create(List.filled(20, 'ab ' * 40).join('\n'));
      decorate([
        for (var i = 1; i < 10; i++) ...[
          decoration(Range(i, 5, i, 7), 'unknown'),
          decoration(Range(i, 8, i, 10), 'red'),
        ],
      ]);
      editor.view.render();
      // Each class once, also one without a look
      expect(asked, unorderedEquals(['unknown', 'red']));
      asked.clear();
      editor.layout.setScrollPosition(.immediate, scrollLeft: 12);
      expect(await row(1), [(72, 96, _kRed)]);
      expect(asked, isEmpty);
      editor.layout.setScrollPosition(.immediate, scrollTop: 1);
      editor.view.render();
      expect(asked, isNotEmpty);
      asked.clear();
      // Both before one picture
      editor.layout.setScrollPosition(.immediate, scrollTop: 24);
      editor.layout.setScrollPosition(.immediate, scrollLeft: 0);
      expect(await row(2), [(84, 108, _kRed)]);
      expect(asked, isNotEmpty);
    });

    test('comes back with a line that has failed', () async {
      create('abcd\nabcd');
      editor.viewModel.setSelections('test', const [Selection(1, 4, 1, 5)]);
      decorate([decoration(const Range(1, 1, 1, 3), 'red')]);
      final whole = await row(1);
      expect(whole, hasLength(2));
      final errors = collectErrors();
      isBroken = true;
      decorate([before(const Range(1, 1, 1, 1), 'broken')]);
      expect(await row(1), isEmpty);
      expect(errors, isNotEmpty);
      // With the next picture, for whatever reason that is made
      isBroken = false;
      expect(await row(1), whole);
    });

    test('of a letter costs no picture, however many there are', () async {
      create(List.filled(1000, 'abcd').join('\n'));
      decorate([
        for (var i = 1; i <= 1000; i++)
          decoration(Range(i, 2, i, 4), i.isEven ? 'red' : 'framed'),
      ]);
      editor.viewModel.setSelections('test', const [Selection(3, 5, 3, 5)]);
      editor.view.render();
      var paints = 0;
      editor.view.backgroundLayer.addListener(() => paints++);
      for (var i = 0; i < 10; i++) {
        editor.viewModel.type('x', 'keyboard');
        editor.view.render();
      }
      expect(editor.model.getLineContent(3), 'abcdxxxxxxxxxx');
      expect(paints, 0);
    });

    test('that has no look because of an error keeps nothing else away', () async {
      create('abcd');
      editor.viewModel.setSelections('test', const [Selection(1, 1, 1, 5)]);
      final selected = await row(1);
      expect(selected, hasLength(1));
      final errors = collectErrors();
      final ids = decorate([decoration(const Range(1, 2, 1, 3), 'red')]);
      final decorated = await row(1);
      expect(decorated, contains((12, 24, _kRed)));
      List<ModelDeltaDecoration> added(String className) => [
        decoration(const Range(1, 2, 1, 3), 'red'),
        decoration(const Range(1, 4, 1, 5), className),
      ];
      final others = editor.model.deltaDecorations(ids, added('wrong'));
      expect(await row(1), selected);
      expect(errors, [isStateError]);
      // It has the same boxes as before the error, which are to be seen again.
      editor.model.deltaDecorations(others, added('other'));
      expect(await row(1), decorated);
      expect(editor.view.lines.getLineText(1), isNotNull);
    });

    test('is there again after an error, when nothing else changes', () async {
      create('abcd');
      final ids = decorate([decoration(const Range(1, 2, 1, 3), 'red')]);
      final decorated = await row(1);
      expect(decorated, [(12, 24, _kRed)]);
      final errors = collectErrors();
      final others = editor.model.deltaDecorations(ids, [
        decoration(const Range(1, 2, 1, 3), 'red'),
        decoration(const Range(1, 4, 1, 5), 'wrong'),
      ]);
      // It is taken away at once.
      expect(await row(1), isEmpty);
      expect(errors, [isStateError]);
      editor.model.deltaDecorations(others, [
        decoration(const Range(1, 2, 1, 3), 'red'),
      ]);
      expect(await row(1), decorated);
    });
  });
}
