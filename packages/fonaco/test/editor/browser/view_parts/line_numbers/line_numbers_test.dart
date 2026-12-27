@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/line_numbers/line_numbers.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';
import '../../../../support/test_editor.dart';
import '../../../../support/test_font.dart';
import '../../../../support/text_canvas.dart';

const _kUsual = Color(0xFFC06000);
const _kActive = Color(0xFF00C060);
const _kDimmed = Color(0xFF6000C0);
const _kMark = Color(0xFFC000C0);
const _kBehind = Color(0xFF408040);
const _kColors = {
  'editorLineNumber.foreground': '#c06000',
  'editorLineNumber.activeForeground': '#00c060',
  'editorLineNumber.dimmedForeground': '#6000c0',
};

void main() {
  setUpAll(loadTestFont);

  late TestEditor editor;
  late LineNumbersOverlay numbers;
  void create(
    String text, {
    EditorOptions? options,
    Map<String, String> colors = _kColors,
    double height = 240,
    double pixelRatio = 2,
  }) {
    final ownEditor = editor = TestEditor(
      text,
      height: height,
      pixelRatio: pixelRatio,
      options: options,
      hasOnlyLines: true,
    );
    editor.context.theme.value = DefaultColorTheme(
      colorRegistry,
      .dark,
      colors,
    );
    final ownNumbers = numbers = LineNumbersOverlay(
      editor.context,
      styleOfDecoration: (className) => switch (className) {
        'mark' => const PartStyle(color: _kMark, background: _kBehind),
        'bold' => const PartStyle(isBold: true),
        'italic' => const PartStyle(isItalic: true),
        'underlined' => const PartStyle(isUnderlined: true),
        'struck' => const PartStyle(isStruckThrough: true),
        _ => null,
      },
    );
    addTearDown(() {
      ownNumbers.dispose();
      ownEditor.dispose();
    });
  }

  EditorLayoutInfo layoutInfo() =>
      editor.configuration.options.get(.layoutInfo);

  /// Paints the numbers. Returns each with where it begins and where its line
  /// does.
  List<(String, double, double)> places() {
    editor
      ..prepare()
      ..prepareParts([numbers]);
    final canvas = TextCanvas();
    numbers.paint(canvas, editor.size);
    final texts = textsOf(numbers);
    return [
      for (final (paragraph, offset) in canvas.paragraphs)
        (
          texts[paragraph]!,
          // On Linux a character of 12 pixels is 11.99998 wide.
          (offset.dx * 1000).round() / 1000,
          // On the baseline of the text beside it
          offset.dy +
              paragraph.alphabeticBaseline -
              editor.lines.typesetter.baselineIn(24),
        ),
    ];
  }

  List<String> texts() => [for (final (text, _, _) in places()) text];

  /// The colors of the lines in view that have a number.
  Future<List<Color>> colors(int count) async {
    editor
      ..prepare()
      ..prepareParts([numbers]);
    final picture = await editor.drawPart(numbers, scale: 4);
    final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) = layoutInfo();
    return [
      for (var i = 0; i < count; i++)
        () {
          for (var y = i * 96; y < (i + 1) * 96; y++) {
            for (
              var x = lineNumbersLeft * 4;
              x < (lineNumbersLeft + lineNumbersWidth) * 4;
              x++
            ) {
              final color = picture.colorAt(x, y);
              if (const [_kUsual, _kActive, _kDimmed, _kMark].contains(color)) {
                return color;
              }
            }
          }
          return const Color(0x00000000);
        }(),
    ];
  }

  void select(int lineNumber, [int column = 1]) =>
      editor.viewModel.setSelections('test', [
        Selection(lineNumber, column, lineNumber, column),
      ]);

  void setNumbers(EditorLineNumbers value) =>
      editor.configuration.updateOptions(EditorOptions(lineNumbers: value));

  List<String> decorate(Range range, String className) =>
      editor.model.deltaDecorations([], [
        ModelDeltaDecoration(
          range: range,
          options: ModelDecorationOptions(
            description: 'test',
            lineNumberClassName: className,
          ),
        ),
      ]);

  /// Prepares it if it wants to be. Returns whether it has to be painted again.
  bool hasChanged() {
    if (!numbers.shouldRender) {
      return false;
    }
    editor
      ..prepare()
      ..prepareParts([numbers]);
    return numbers.hasChanged;
  }

  group('LineNumbersOverlay', () {
    test('has the numbers at the right, each beside its line', () {
      create(List.filled(12, 'a').join('\n'));
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          layoutInfo();
      final right = lineNumbersLeft + lineNumbersWidth;
      expect(places(), [
        for (var i = 1; i <= 10; i++)
          ('$i', right - '$i'.length * 12.0, (i - 1) * 24.0),
      ]);
      editor.layout.setScrollPosition(.immediate, scrollTop: 40);
      expect(places().take(2), [
        ('2', right - 12.0, -16.0),
        ('3', right - 12.0, 8.0),
      ]);
    });

    test('has space between the digits as between letters', () {
      create('a\nb', options: EditorOptions(letterSpacing: 3));
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          layoutInfo();
      // The engine puts half of the space before the first one.
      final start = places().first.$2 + 1.5;
      expect(start, lineNumbersLeft + lineNumbersWidth - 15);
    });

    test('numbers only the first part of a wrapped line', () {
      create('${'x' * 60}\nb', options: EditorOptions(wordWrap: .on));
      expect(editor.viewModel.lineCount, greaterThan(3));
      final all = places();
      expect([for (final (text, _, _) in all) text], ['1', '2']);
      expect(all.last.$3, (editor.viewModel.lineCount - 1) * 24.0);
    });

    test('shows nothing when it is off', () {
      create('a\nb', options: EditorOptions(lineNumbers: .off));
      expect(places(), isEmpty);
      setNumbers(.on);
      expect(texts(), ['1', '2']);
    });

    test('counts from the cursor', () {
      create(
        List.filled(6, 'a').join('\n'),
        options: EditorOptions(lineNumbers: .relative),
      );
      select(3);
      final all = places();
      expect([for (final (text, _, _) in all) text], '213123'.split(''));
      // That of the cursor stands at the left.
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          layoutInfo();
      expect(all[2].$2, lineNumbersLeft);
      expect(all[3].$2, lineNumbersLeft + lineNumbersWidth - 12);
      select(6);
      expect(texts(), '543216'.split(''));
      setNumbers(.on);
      expect(places()[5].$2, lineNumbersLeft + lineNumbersWidth - 12);
    });

    test('shows every tenth, that of the cursor and the last', () {
      create(
        '${List.filled(12, 'a').join('\n')}\n${'x' * 60}',
        options: EditorOptions(lineNumbers: .interval, wordWrap: .on),
        height: 800,
      );
      select(4);
      // Upstream leaves the last one out, as the view has more lines.
      expect(editor.viewModel.lineCount, greaterThan(13));
      expect(texts(), ['4', '10', '13']);
    });

    test('shows what the application says', () {
      create(
        'a\nb\nc',
        options: EditorOptions(
          lineNumbers: .custom((it) => it == 2 ? '' : '<b>$it</b>'),
        ),
      );
      // A text, where upstream takes it for HTML
      expect(texts(), ['<b>1</b>', '<b>3</b>']);
    });

    test('takes spaces as HTML does', () {
      create(
        'a\nb\nc\nd',
        options: EditorOptions(
          lineNumbers: .custom(
            (it) => const ['', ' 1 ', ' \t\n', 'L  \n3', '\u00a04'][it],
          ),
        ),
      );
      decorate(const Range(1, 1, 4, 1), 'mark');
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          layoutInfo();
      final right = lineNumbersLeft + lineNumbersWidth;
      expect(places(), [
        ('1', right - 12.0, 0.0),
        ('L 3', right - 36.0, 48.0),
        // This one is no space for HTML either.
        ('\u00a04', right - 24.0, 72.0),
      ]);
    });

    test('goes on to the right when it is too wide', () {
      create(
        'a',
        options: EditorOptions(lineNumbers: .custom((_) => 'x' * 40)),
      );
      expect(places().single.$2, layoutInfo().lineNumbersLeft);
    });

    test('has another color at the cursor', () async {
      create('a\nb\nc');
      select(2);
      expect(await colors(3), [_kUsual, _kActive, _kUsual]);
      // The first cursor counts.
      editor.viewModel.setSelections('test', const [
        Selection(3, 1, 3, 1),
        Selection(1, 1, 1, 1),
      ]);
      expect(await colors(3), [_kUsual, _kUsual, _kActive]);
    });

    test('shows the number of an empty last line as asked', () async {
      create('a\n', options: EditorOptions(renderFinalNewline: .on));
      expect(texts(), ['1', '2']);
      expect(await colors(2), [_kActive, _kUsual]);
      editor.configuration.updateOptions(
        EditorOptions(renderFinalNewline: .dimmed),
      );
      expect(await colors(2), [_kActive, _kDimmed]);
      select(2);
      expect(await colors(2), [_kUsual, _kDimmed]);
      editor.configuration.updateOptions(
        EditorOptions(renderFinalNewline: .off),
      );
      expect(texts(), ['1']);
      // With more lines in the view than in the text
      editor.configuration.updateOptions(EditorOptions(wordWrap: .on));
      editor.model.setValue('${'x' * 60}\n');
      expect(editor.viewModel.lineCount, greaterThan(2));
      expect(texts(), ['1']);
      editor.model.setValue('a\n');
      select(2);
      // It is not empty any more.
      editor.viewModel.type('x', 'keyboard');
      expect(texts(), ['1', '2']);
    });

    test('dims the usual color if there is no other', () async {
      create(
        'a\n',
        options: EditorOptions(renderFinalNewline: .dimmed),
        colors: const {'editorLineNumber.foreground': '#ff0000'},
      );
      editor
        ..prepare()
        ..prepareParts([numbers]);
      final picture = await editor.drawPart(numbers, scale: 4);
      var alpha = 0.0;
      for (var y = 96; y < 192; y++) {
        for (var x = 0; x < layoutInfo().contentLeft * 4; x++) {
          alpha = math.max(alpha, picture.colorAt(x, y).a);
        }
      }
      expect(alpha, closeTo(0.4, 0.01));
    });

    test('has the look of a decoration', () async {
      create('a\nb\nc\nd');
      final ids = decorate(const Range(1, 1, 2, 1), 'mark');
      expect(await colors(3), [_kMark, _kMark, _kUsual]);
      final EditorLayoutInfo(:lineNumbersLeft, :lineNumbersWidth) =
          layoutInfo();
      Future<Rect?> background() async =>
          (await editor.drawPart(numbers))
              .inkIn(const .fromLTWH(0, 24, 400, 24));
      expect(
        await background(),
        Rect.fromLTWH(
          lineNumbersLeft.toDouble(),
          0,
          lineNumbersWidth.toDouble(),
          24,
        ).shift(const Offset(0, 24)),
      );
      // Another one adds to it.
      decorate(const Range(1, 1, 1, 1), 'bold');
      expect(await colors(1), [_kMark]);
      editor.model.deltaDecorations(ids, []);
      expect(await colors(2), [_kActive, _kUsual]);
      expect((await background())!.width, lessThan(13));
      // No number, no background
      setNumbers(.custom((_) => ''));
      decorate(const Range(1, 1, 4, 1), 'mark');
      expect(places(), isEmpty);
      expect(await background(), null);
    });

    test('has all that a class adds to its characters', () async {
      create('8');
      Future<List<Color>> pixels() async {
        editor
          ..prepare()
          ..prepareParts([numbers]);
        final picture = await editor.drawPart(numbers);
        return [
          for (var y = 0; y < 24; y++)
            for (var x = 0; x < layoutInfo().contentLeft; x++)
              picture.colorAt(x, y),
        ];
      }

      final seen = [await pixels()];
      for (final className in const [
        ...['bold', 'italic', 'underlined', 'struck'],
      ]) {
        final ids = decorate(const Range(1, 1, 1, 1), className);
        final now = await pixels();
        for (final before in seen) {
          expect(now, isNot(before), reason: className);
        }
        seen.add(now);
        editor.model.deltaDecorations(ids, []);
      }
    });

    test('has a background of whole pixels of the screen', () async {
      for (final pixelRatio in const [1.25, 1.5, 1.75]) {
        create(
          'a',
          options: EditorOptions(fontSize: 15, lineHeight: 24),
          pixelRatio: pixelRatio,
        );
        decorate(const Range(1, 1, 1, 1), 'mark');
        editor
          ..prepare()
          ..prepareParts([numbers]);
        final picture = await editor.drawPart(numbers, scale: pixelRatio);
        expect(
          {for (var x = 0; x < picture.width; x++) picture.colorAt(x, 1)},
          {const Color(0x00000000), _kBehind},
          reason: '$pixelRatio',
        );
      }
    });

    test('keeps no paragraph that it does not need', () {
      create(List.filled(100, 'a').join('\n'));
      List<bool> areDisposed(Iterable<Paragraph> paragraphs) => [
        for (final paragraph in paragraphs) paragraph.debugDisposed,
      ];
      Set<Paragraph> paragraphs() {
        places();
        return textsOf(numbers).keys.toSet();
      }

      final first = paragraphs();
      editor.layout.setScrollPosition(.immediate, scrollTop: 24);
      final second = paragraphs();
      expect(areDisposed(first.difference(second)), [true]);
      expect(areDisposed(second), everyElement(isFalse));
      // Those of another font
      numbers.onFontsChanged();
      final third = paragraphs();
      expect(areDisposed(second), everyElement(isTrue));
      // That of a line which has the cursor now, until the line goes.
      select(5);
      paragraphs();
      expect(areDisposed(third), everyElement(isFalse));
      editor.layout.setScrollPosition(.immediate, scrollTop: 24 * 20);
      paragraphs();
      expect(areDisposed(third), everyElement(isTrue));
      editor.layout.setScrollPosition(.immediate, scrollTop: 0);
      final last = paragraphs();
      select(6);
      paragraphs();
      // Only that of line 5 with the cursor
      expect(areDisposed(last).where((it) => it), hasLength(1));
      numbers.dispose();
      expect(areDisposed(last), everyElement(isTrue));
    });

    test('makes only the numbers that are new', () {
      create(List.filled(100, 'a').join('\n'));
      places();
      final before = numbers.texts;
      expect(before, hasLength(10));
      editor.layout.setScrollPosition(.immediate, scrollTop: 24);
      places();
      final after = numbers.texts;
      expect(after.values, contains('11'));
      expect(after.values, isNot(contains('1')));
      expect(after.keys.where((it) => !before.containsKey(it)), hasLength(1));
      // That of the cursor before and now
      select(5);
      places();
      expect(
        numbers.texts.keys.where((it) => !after.containsKey(it)),
        hasLength(1),
      );
      editor.changeTheme(.light);
      editor.context.theme.value = editor.theme;
      final light = numbers.texts;
      places();
      expect(numbers.texts.keys.any(light.containsKey), isFalse);
      final other = numbers.texts;
      numbers.onFontsChanged();
      expect(hasChanged(), isTrue);
      expect(numbers.texts.keys.any(other.containsKey), isFalse);
      final font = numbers.texts;
      editor.configuration.updateOptions(EditorOptions(fontSize: 15));
      expect(hasChanged(), isTrue);
      expect(numbers.texts.keys.any(font.containsKey), isFalse);
    });

    test('keeps the number of the line of the cursor as it is without', () {
      create(List.filled(100, 'a').join('\n'));
      select(5);
      places();
      var before = numbers.texts;
      List<String> madeFor(int line) {
        select(line);
        places();
        final after = numbers.texts;
        final made = [
          for (final MapEntry(:key, :value) in after.entries)
            if (!before.containsKey(key)) value,
        ];
        before = after;
        return made;
      }

      // That of line 5 without the cursor was not there yet.
      expect(madeFor(6), unorderedEquals(['5', '6']));
      expect(madeFor(7), ['7']);
      expect(madeFor(6), ['6']);
      expect(numbers.texts, hasLength(10 + 1));
      // They go with their line.
      editor.layout.setScrollPosition(.immediate, scrollTop: 24 * 20);
      places();
      expect(numbers.texts, hasLength(10));
    });

    test('is painted again only when a number is different', () {
      create(List.filled(100, 'abc').join('\n'));
      hasChanged();
      expect(hasChanged(), isFalse);
      select(1, 3);
      expect(numbers.shouldRender, isFalse);
      editor.viewModel.type('x', 'keyboard');
      expect(numbers.shouldRender, isTrue);
      expect(hasChanged(), isFalse);
      select(2);
      expect(hasChanged(), isTrue);
      // The first cursor counts.
      editor.viewModel.setSelections('test', const [
        Selection(2, 1, 2, 1),
        Selection(4, 1, 4, 1),
      ]);
      expect(numbers.shouldRender, isFalse);
      editor.viewModel.setSelections('test', const [
        Selection(3, 1, 3, 1),
        Selection(4, 1, 4, 1),
      ]);
      expect(hasChanged(), isTrue);
      // The text gets wider.
      editor.layout.maxLineWidth = 5000;
      expect(numbers.shouldRender, isFalse);
      // Out of view before and now
      select(50);
      expect(hasChanged(), isTrue);
      select(60);
      expect(hasChanged(), isFalse);
      setNumbers(.relative);
      expect(hasChanged(), isTrue);
      select(61);
      expect(hasChanged(), isTrue);
      editor.viewModel.hasFocus = true;
      expect(numbers.shouldRender, isFalse);
      editor.layout.setScrollPosition(.immediate, scrollLeft: 10);
      expect(numbers.shouldRender, isFalse);
      editor.layout.setScrollPosition(.immediate, scrollTop: 10);
      expect(hasChanged(), isTrue);
      editor.model.setValue('a\nb');
      expect(hasChanged(), isTrue);
    });

    test('asks for digits of one width', () {
      create('1');
      places();
      expect(numbers.typesetter!.hasTabularDigits, isTrue);
    });

    test('knows which decorations concern it', () {
      create('a');
      for (final affects in const [false, true]) {
        numbers
          ..onDidRender()
          ..handleEvents([
            ViewDecorationsChangedEvent(
              affectsMinimap: true,
              affectsOverviewRuler: true,
              affectsGlyphMargin: true,
              affectsLineNumber: affects,
            ),
          ]);
        expect(numbers.shouldRender, affects);
      }
      numbers
        ..onDidRender()
        ..handleEvents(const [ViewTokensColorsChangedEvent()]);
      expect(numbers.shouldRender, isFalse);
    });

    test('shows the others again after an error', () {
      var fails = true;
      create(
        'a\nb',
        options: EditorOptions(
          lineNumbers: .custom((it) => fails && it == 2 ? throw 'No' : '$it'),
        ),
      );
      expect(places, throwsA('No'));
      final canvas = TextCanvas();
      numbers.paint(canvas, editor.size);
      expect(canvas.paragraphs, isEmpty);
      fails = false;
      expect(texts(), ['1', '2']);
      expect(numbers.hasChanged, isTrue);
    });
  });
}
