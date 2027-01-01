@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/config/font_style.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/painted_baseline.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/view_line.dart';

import '../../../../support/test_font.dart';

const _kWhite = Color(0xFFFFFFFF);
const _kRed = Color(0xFFFF0000);
const _kGreen = Color(0xFF00FF00);
const _kBlue = Color(0xFF0000FF);

/// By how much a character that is drawn can be wider or less wide than in the
/// font. On Linux the engine scales a font by a rounded factor, and one of 12
/// pixels takes 11.99998. A place that is computed has no such error.
const _kErrorOfCharacter = 1e-4;

/// Tokens whose class is `mtk` with the number behind each end.
class _Tokens(final List<(int, int)> _tokens) implements IViewLineTokens {
  @override
  bool equals(IViewLineTokens other) =>
      other is _Tokens && listEquals(other._tokens, _tokens);

  @override
  int get count => _tokens.length;

  @override
  int getEndOffset(int tokenIndex) => _tokens[tokenIndex].$1;

  @override
  String getClassName(int tokenIndex) => 'mtk${_tokens[tokenIndex].$2}';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PartStyle? _styleOf(String className) => switch (className) {
  'mtk2' => const PartStyle(color: _kRed),
  'mtk3' => const PartStyle(color: _kGreen),
  'mtk5' => const PartStyle(isUnderlined: true),
  'mtk20' => const PartStyle(isUnderlined: true, underlineColor: _kRed),
  'mtk21' => const PartStyle(
    isUnderlined: true,
    underlineColor: _kRed,
    isUnderlineThick: true,
  ),
  'mtk6' => const PartStyle(isBold: true),
  'mtk7' => const PartStyle(isItalic: true),
  'mtk8' => const PartStyle(isStruckThrough: true),
  'mtk9' => const PartStyle(background: _kBlue),
  'mtk10' => const PartStyle(
    color: _kRed,
    background: _kBlue,
    isImportant: true,
  ),
  'mtkoverflow' => const PartStyle(background: _kGreen, border: _kRed),
  'before' => const PartStyle(emptyWidth: 40),
  'after' => const PartStyle(emptyWidth: 30),
  'dots' => const PartStyle(placeholder: (text: '=', margin: 0.5)),
  'wide-dots' => const PartStyle(
    emptyWidth: 50,
    placeholder: (text: '=', margin: 0.5),
  ),
  _ => null,
};

/// Counts the lines that it makes.
class _CountingTypesetter({
  required super.font,
  required super.defaultStyle,
  required super.styleOf,
}) extends LineTypesetter {
  int count = 0;

  @override
  LineText typeset(RenderLineInput line, {required bool hasOtherFonts}) {
    count++;
    return super.typeset(line, hasOtherFonts: hasOtherFonts);
  }
}

void main() {
  late FontInfo font;
  late LineTypesetter typesetter;

  FontInfo fontOf(
    double size, {
    double letterSpacing = 0,
    double pixelRatio = 2,
    String family = kTestFontFamily,
  }) {
    final fonts = FontMeasurements(readCharWidths);
    addTearDown(fonts.dispose);
    return fonts.readFontInfo(
      BareFontInfo.fromOptions(
        EditorOptions(
          fontFamily: family,
          fontSize: size,
          letterSpacing: letterSpacing,
        ).validate(),
        pixelRatio: pixelRatio,
      ),
    );
  }

  LineTypesetter typesetterOf(FontInfo font) => LineTypesetter(
    font: font,
    defaultStyle: const PartStyle(color: _kWhite),
    styleOf: _styleOf,
  );

  setUpAll(() async {
    await loadTestFont();
    font = fontOf(20);
    typesetter = typesetterOf(font);
  });

  RenderLineInput inputOf(
    String text, {
    List<(int, int)>? tokens,
    List<LineDecoration> decorations = const [],
    bool isMonospace = true,
    bool hasLigatures = false,
    bool containsRtl = false,
    bool usesTwoCells = false,
    bool showsControls = true,
    int limit = -1,
    RenderWhitespace whitespace = .none,
    EditorTextDirection? direction,
    double? spaceWidth,
    int indent = 0,
    int tabSize = 4,
    bool hasSmallArrow = true,
  }) => RenderLineInput(
    useMonospaceOptimizations: isMonospace,
    canUseHalfwidthRightwardsArrow: hasSmallArrow,
    lineContent: text,
    continuesWithWrappedLine: false,
    isBasicAscii: text.codeUnits.every((c) => c < 127),
    containsRtl: containsRtl,
    fauxIndentLength: indent,
    lineTokens: _Tokens(tokens ?? [(text.length, 1)]),
    lineDecorations: decorations,
    tabSize: tabSize,
    startVisibleColumn: 0,
    spaceWidth: spaceWidth ?? font.spaceWidth,
    middotWidth: font.middotWidth,
    wsmiddotWidth: font.wsmiddotWidth,
    stopRenderingLineAfter: limit,
    renderWhitespace: whitespace,
    renderControlCharacters: showsControls,
    fontLigatures: hasLigatures,
    selectionsOnLine: null,
    textDirection: direction,
    verticalScrollbarSize: 14,
    useTwoCellFullwidthCharacters: usesTwoCells,
  );

  LineText typeset(RenderLineInput input, {bool hasOtherFonts = false}) {
    final line = typesetter.typeset(input, hasOtherFonts: hasOtherFonts);
    addTearDown(line.dispose);
    return line;
  }

  List<double> leftsOf(LineText line, int length) => [
    for (var column = 1; column <= length + 1; column++) line.getLeft(column),
  ];

  /// The colors of a picture of [width] by 30 pixels.
  Future<Uint32List> draw(int width, void Function(Canvas) paint) async {
    final recorder = PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, 30);
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint32List();
  }

  Future<Uint32List> drawLine(LineText line, int width, {double from = 0}) =>
      draw(
        width,
        (canvas) =>
            line.paint(canvas, Offset(-from, 22), from: from, to: from + width),
      );

  /// The same text as one paragraph.
  Paragraph paragraphOf(String text) {
    final builder = ParagraphBuilder(ParagraphStyle())
      ..pushStyle(font.toTextStyle(color: _kWhite))
      ..addText(text);
    final paragraph = builder.build()
      ..layout(const ParagraphConstraints(width: .infinity));
    addTearDown(paragraph.dispose);
    return paragraph;
  }

  test('computes the places in plain text as the engine has them', () {
    for (final text in ['', 'a', 'if (a) {', '\ta \t b\t', '  \u0001x']) {
      final input = inputOf(text);
      final computed = typeset(input);
      final measured = typeset(input, hasOtherFonts: true);
      expect(computed.isWidthKnown, true);
      expect(
        leftsOf(measured, text.length),
        leftsOf(computed, text.length).map((left) => closeTo(left, 1e-3)),
        reason: text,
      );
      expect(measured.width, closeTo(computed.width, 1e-3));
    }
    expect(leftsOf(typeset(inputOf('\ta \tb')), 5), [
      for (final cells in [0, 4, 5, 6, 8, 9]) closeTo(12.0 * cells, 1e-3),
    ]);
  });

  test('has the places of marks, emoji and Vietnamese from the engine', () {
    // The last letter is one of two code units with a mark behind it.
    const text = 'Việt \u{1F600}e\u0301x';
    final line = typeset(inputOf(text));
    final paragraph = paragraphOf(text);
    for (final offset in [0, 1, 2, 3, 4, 5, 7, 9]) {
      expect(
        line.getLeft(offset + 1),
        closeTo(
          paragraph.getGlyphInfoAt(offset)!.graphemeClusterLayoutBounds.left,
          1e-3,
        ),
        reason: '$offset',
      );
    }
    expect(line.getLeft(text.length + 1), closeTo(line.width, 1e-3));
    expect(line.width, closeTo(paragraph.maxIntrinsicWidth, 1e-3));
  });

  test('begins behind its indentation, also with an accent', () {
    List<Matcher> cells(List<int> counts) => [
      for (final count in counts) closeTo(12.0 * count, 1e-3),
    ];
    // An accent whose letter is on the line above
    const text = '  \u0301 x';
    expect(
      leftsOf(typeset(inputOf(text, indent: 2)), text.length),
      cells([0, 1, 2, 2, 3, 4]),
    );
    expect(
      leftsOf(typeset(inputOf(text.substring(1), indent: 1)), text.length - 1),
      cells([0, 1, 1, 2, 3]),
    );
    expect(
      leftsOf(typeset(inputOf(text)), text.length),
      cells([0, 1, 1, 2, 3, 4]),
    );
    expect(
      leftsOf(typeset(inputOf('  éx', indent: 2)), 4),
      cells([0, 1, 2, 3, 4]),
    );
  });

  test('divides a long line without a change of its places', () {
    for (final text in [
      'const value = [1, 2, 3]; ' * 60,
      'Tiếng Việt có dấu ' * 60,
      'x' * 1500,
      '漢字' * 400,
      'é' * 900,
    ]) {
      final line = typeset(inputOf(text), hasOtherFonts: true);
      // What cannot be divided is laid out to be drawn anyway.
      expect(line.isWidthKnown, text.startsWith('é'));
      final paragraph = paragraphOf(text.replaceAll(' ', '\u00A0'));
      expect(line.width, closeTo(paragraph.maxIntrinsicWidth, 0.1));
      expect(line.isWidthKnown, true);
      for (var offset = 0; offset < text.length; offset += 7) {
        expect(
          line.getLeft(offset + 1),
          closeTo(
            paragraph.getGlyphInfoAt(offset)!.graphemeClusterLayoutBounds.left,
            0.1,
          ),
          reason: '$offset of ${text.substring(0, 5)}',
        );
      }
    }
  });

  test('draws a long line in pieces as in one', () async {
    for (final text in ['const value = [1, 2]; ' * 50, 'x' * 1100]) {
      final paragraph = paragraphOf(text.replaceAll(' ', '\u00A0'));
      for (final (hasOtherFonts, hasLigatures) in [
        (false, false),
        // Then a word is not divided into parts.
        (false, true),
        (true, false),
      ]) {
        final line = typeset(
          inputOf(text, hasLigatures: hasLigatures),
          hasOtherFonts: hasOtherFonts,
        );
        for (final from in [0.0, 2300.0, 4700.0, 12900.0, 2300.0]) {
          expect(
            await drawLine(line, 400, from: from),
            await draw(
              400,
              (canvas) => canvas.drawParagraph(
                paragraph,
                Offset(-from, 22 - paragraph.paintedBaseline),
              ),
            ),
            reason: '$from, $hasOtherFonts, $hasLigatures',
          );
          line.release(from: from, to: from + 400);
        }
      }
    }
  });

  test('leaves the digits as the font has them', () {
    // Only the numbers of the lines ask for some of one width.
    expect(typesetter.hasTabularDigits, isFalse);
  });

  test('draws the last of many signs in its cell', () async {
    const scale = 8;
    const margin = 20;
    // Such a character has no place that a 32-bit number has exactly.
    for (final size in [14.0, 16.0]) {
      final cell = size * 0.6;
      final small = typesetterOf(fontOf(size));

      /// How far right of [left] the last character begins, which alone is red.
      Future<double> inkFrom(double left, String text) async {
        final line = small.typeset(
          inputOf(
            text,
            // White space does not have the color of its token.
            decorations: [
              LineDecoration(text.length, text.length + 1, 'mtk2', .regular),
            ],
            spaceWidth: cell,
            whitespace: .all,
            tabSize: 2,
          ),
          hasOtherFonts: false,
        );
        addTearDown(line.dispose);
        expect(line.getLeft(text.length), closeTo(left, 1e-6));
        final from = left - margin;
        const width = 2 * margin * scale;
        final pixels = await draw(width, (canvas) {
          canvas.scale(scale.toDouble());
          line.paint(
            canvas,
            Offset(-from, 7),
            from: from,
            to: from + 2 * margin,
          );
        });
        bool isRed(int color) => color & 0xFF != 0 && color & 0xFFFF00 == 0;
        final first = [
          for (var x = 0; x < width; x++)
            if ([for (var y = 0; y < 30; y++) pixels[y * width + x]].any(isRed))
              x,
        ].first;
        return first / scale - margin;
      }

      // Each with the cells it takes, and those in front of its last character
      for (final (signs, cells, before) in [
        ('=', 1, 0),
        ('=-', 2, 1),
        (' ', 1, 0),
        ('\t', 2, 0),
        (' \t', 2, 1),
      ]) {
        final count = 9998 ~/ cells;
        expect(
          await inkFrom(((count - 1) * cells + before) * cell, signs * count),
          closeTo(await inkFrom(before * cell, signs), 0.5),
          reason: '$size, "$signs"',
        );
      }
    }
  });

  test('draws a character alone where it stands in a line', () async {
    final line = typeset(inputOf('gH'));
    final baseline = typesetter.baselineIn(30);
    final expected = await draw(
      24,
      (canvas) => line.paint(canvas, Offset(0, baseline), from: 0, to: 24),
    );
    expect(expected.any((color) => color != 0), isTrue);
    expect(
      await draw(24, (canvas) {
        for (final (i, text) in ['g', 'H'].indexed) {
          typesetter.paintAlone(
            canvas,
            Offset(i * 12, 0),
            text,
            classNames: 'mtk2',
            color: _kWhite,
            lineHeight: 30,
          );
        }
      }),
      expected,
    );
  });

  test('gives each part its color', () async {
    // The white space takes the color of what is beside it.
    final line = typeset(
      inputOf('HH HH HH', tokens: [(2, 2), (3, 1), (5, 2), (6, 1), (8, 3)]),
    );
    final colors = await drawLine(line, 96);
    Set<int> colorsBetween(int from, int to) => {
      for (var y = 0; y < 30; y++)
        for (var x = from; x < to; x++)
          // Red, green and blue, without the edges of the characters
          if (colors[96 * y + x] >>> 24 == 0xFF) colors[96 * y + x] & 0xFFFFFF,
    };
    expect(colorsBetween(0, 24), {0x0000FF});
    expect(colorsBetween(24, 36), isEmpty);
    expect(colorsBetween(36, 60), {0x0000FF});
    expect(colorsBetween(72, 96), {0x00FF00});
  });

  test('draws a line below underlined white space only', () async {
    Future<bool> hasInk(int token) async {
      final line = typeset(
        inputOf('a  b', tokens: [(1, 1), (3, token), (4, 1)]),
      );
      final colors = await drawLine(line, 48);
      return [
        for (var y = 0; y < 30; y++)
          for (var x = 14; x < 34; x++) colors[48 * y + x],
      ].any((color) => color != 0);
    }

    expect(await hasInk(5), true);
    expect(await hasInk(2), false);
  });

  test('draws the line in its own color, and a thick one', () async {
    Future<int> countInk(int token) async {
      final colors = await drawLine(
        typeset(inputOf('a  b', tokens: [(1, 1), (3, token), (4, 1)])),
        48,
      );
      final ink = [
        for (var y = 0; y < 30; y++)
          for (var x = 14; x < 34; x++)
            if (colors[48 * y + x] case final color when color != 0) color,
      ];
      // The bytes are red, green, blue and the opacity.
      expect(ink.map((color) => color & 0xFFFF00).toSet(), {0});
      return ink.fold<int>(0, (sum, color) => sum + (color >>> 24));
    }

    final thickness = await countInk(21) / await countInk(20);
    expect(thickness, closeTo(2, 0.05));
  });

  test('is another look with another line', () {
    const line = PartStyle(isUnderlined: true, underlineColor: _kRed);
    expect(const PartStyle().merge(line), line);
    expect(line.merge(const PartStyle()), line);
    expect(line, isNot(const PartStyle(isUnderlined: true)));
    expect(
      line,
      isNot(
        const PartStyle(
          isUnderlined: true,
          underlineColor: _kRed,
          isUnderlineThick: true,
        ),
      ),
    );
  });

  test('has room for what stands before and behind the text', () {
    const before = LineDecoration(1, 1, 'before', .before);
    const after = LineDecoration(1, 1, 'after', .after);
    LineText empty(List<LineDecoration> decorations) =>
        typeset(inputOf('', decorations: decorations));
    expect(empty([before]).getLeft(1), 40);
    String textOf(String className) => typeset(
      inputOf('a', decorations: [LineDecoration(1, 1, className, .before)]),
    ).texts.single.join();
    // Room is there for the engine, but not without a width.
    expect(textOf('before'), '\uFFFCa');
    expect(textOf('unknown'), 'a');
    expect(empty([before, before]).getLeft(1), 80);
    expect(empty([after]).getLeft(1), 0);
    expect(empty([before, after]).getLeft(1), 40);
    expect(empty([before, after]).width, 70);
    final line = typeset(inputOf('ab', decorations: const [before]));
    expect(leftsOf(line, 2), [40, closeTo(52, 1e-3), closeTo(64, 1e-3)]);
  });

  test('has what stands for something hidden behind the text', () async {
    LineText create(
      String text,
      List<String> classes, {
      EditorTextDirection? direction,
    }) => typeset(
      inputOf(
        text,
        containsRtl: direction == .rtl,
        direction: direction,
        decorations: [
          for (final name in classes)
            LineDecoration(text.length + 1, text.length + 1, name, .after),
        ],
      ),
    );
    List<bool> isAt(LineText line, List<double> places) => [
      for (final place in places) line.hasPlaceholderAt(place),
    ];

    // A character of 12 pixels, with 10 at each side
    final line = create('ab', ['dots']);
    expect(line.width, closeTo(56, 1e-3));
    expect(isAt(line, [-1, 0, 23, 25, 55, 57]), [
      false,
      false,
      false,
      true,
      true,
      false,
    ]);
    // To its edges. Without a text it is as wide as the line, whatever the width of a
    // character is on this system.
    final alone = create('', ['dots']);
    expect(isAt(alone, [0, alone.width]), [true, false]);
    final pixels = await drawLine(line, 60);
    final columns = {
      for (final (i, color) in pixels.indexed)
        if (color != 0 && i % 60 >= 24) i % 60,
    };
    // In the character of 12 pixels behind the room at its left
    expect(columns.reduce(math.min), inInclusiveRange(33, 39));
    expect(columns.reduce(math.max), inInclusiveRange(40, 46));

    expect(create('ab', ['wide-dots']).width, closeTo(74, 1e-3));
    expect(isAt(create('ab', ['after']), [25, 40]), [false, false]);
    expect(isAt(create('ab', []), [5, 23]), [false, false]);
    // One behind the other, and one behind room for something else
    final two = create('ab', ['dots', 'wide-dots']);
    expect(isAt(two, [23, 25, 55, 57, 105, 107]), [
      false,
      true,
      true,
      true,
      true,
      false,
    ]);
    expect(isAt(create('ab', ['dots', 'after']), [25, 53, 55, 85]), [
      false,
      false,
      true,
      true,
    ]);
    expect(isAt(create('', ['dots']), [-1, 1, 31, 33]), [
      false,
      true,
      true,
      false,
    ]);
    // It is at the left of a line from right to left.
    final reversed = create('\u05D0\u05D1', ['dots'], direction: .rtl);
    expect(isAt(reversed, [-1, 1, 31, 33, 55]), [
      false,
      true,
      true,
      false,
      false,
    ]);

    // The button for a line that is too long is at its left.
    final long = typeset(
      inputOf(
        '\u05D0' * 40,
        containsRtl: true,
        direction: .rtl,
        limit: 30,
        decorations: const [LineDecoration(31, 31, 'dots', .after)],
      ),
    );
    final end = long.getLeft(31);
    expect(isAt(long, [end - 34, end - 30, end - 2, end + 2]), [
      false,
      true,
      true,
      false,
    ]);
  });

  test('puts a full-width character into the middle of two cells', () async {
    final line = typeset(inputOf('a漢b', usesTwoCells: true));
    expect(leftsOf(line, 3), [
      for (final cells in [0, 1, 3, 4]) closeTo(12.0 * cells, 1e-3),
    ]);
    final colors = await drawLine(line, 48);
    final inked = [
      for (var x = 12; x < 36; x++)
        if ([for (var y = 0; y < 30; y++) colors[48 * y + x]]
            .any((c) => c != 0))
          x,
    ];
    expect((inked.first - 12) - (35 - inked.last), inInclusiveRange(-1, 1));
  });

  test('has the places in white space that is shown in another font', () {
    final line = typeset(inputOf(' \ta', isMonospace: false, whitespace: .all));
    expect(leftsOf(line, 3), [
      for (final cells in [0, 1, 4, 5]) closeTo(12.0 * cells, 1e-3),
    ]);
  });

  test('has the places in a tab at which it is divided', () async {
    for (final (count, spaces) in [(200, 4), (201, 3), (398, 2), (399, 1)]) {
      final text = '${'x' * count}\t${'y' * 10}';
      final paragraph = paragraphOf(
        '${'x' * count}${'\u00A0' * spaces}yyyyyyyyyy',
      );
      for (final hasTokenOfItsOwn in [false, true]) {
        final line = typeset(
          inputOf(
            text,
            tokens: [
              if (hasTokenOfItsOwn) ...[(count, 1), (count + 1, 2)],
              (text.length, 1),
            ],
          ),
        );
        final left = 12.0 * (count + spaces);
        expect(line.getLeft(count + 2), left);
        expect(
          await drawLine(line, 200, from: left - 60),
          await draw(
            200,
            (canvas) => canvas.drawParagraph(
              paragraph,
              Offset(60 - left, 22 - paragraph.paintedBaseline),
            ),
          ),
          reason: '$count, $hasTokenOfItsOwn',
        );
      }
    }
  });

  test('has the end of a text from right to left on its left side', () {
    final line = typeset(
      inputOf(
        'ab \u05D0\u05D1\u05D2',
        tokens: [(3, 1), (6, 2)],
        containsRtl: true,
      ),
    );
    expect(leftsOf(line, 6), [
      for (final left in [0, 12, 24, 72, 60, 48, 36]) closeTo(left, 1e-3),
    ]);
    // Of one character
    final short = typeset(
      inputOf('a\u05D0', tokens: [(1, 1), (2, 2)], containsRtl: true),
    );
    expect(leftsOf(short, 2), [
      for (final left in [0, 24, 12]) closeTo(left, 1e-3),
    ]);
    // In front of what stands behind it
    final decorated = typeset(
      inputOf(
        '\u05D0\u05D1',
        containsRtl: true,
        decorations: const [LineDecoration(3, 3, 'after', .after)],
      ),
    );
    expect(leftsOf(decorated, 2), [
      for (final left in [24, 12, 24]) closeTo(left, 1e-3),
    ]);
  });

  group('the column at a place is the one', () {
    /// The column whose cursor is nearest, the first of two as near.
    int nearestTo(double left, List<double> lefts) {
      var nearest = 0;
      for (var i = 1; i < lefts.length; i++) {
        if ((lefts[i] - left).abs() < (lefts[nearest] - left).abs()) {
          nearest = i;
        }
      }
      return nearest + 1;
    }

    test('whose cursor is nearest', () {
      for (final (text, hasOtherFonts) in [
        for (final text in [
          'a',
          'if (a) {',
          '\ta \t b\t',
          '\t\t',
          'const value = [1, 2]; ' * 30,
        ])
          for (final hasOtherFonts in [false, true]) (text, hasOtherFonts),
        ('Việt ở \u{1F600} x', false),
        ('é, const value = [1, 2]; ' * 30, false),
      ]) {
        final line = typeset(inputOf(text), hasOtherFonts: hasOtherFonts);
        final lefts = leftsOf(line, text.length);
        for (var left = -20.5; left < line.width + 30; left += 7) {
          expect(
            line.getColumnAt(left, lastColumn: text.length + 1),
            nearestTo(left, lefts),
            reason: '$left of ${text.length} $hasOtherFonts',
          );
        }
      }
    });

    test('in front of the half of a character on which the mouse is', () {
      for (final hasOtherFonts in [false, true]) {
        final line = typeset(inputOf('ab\tc'), hasOtherFonts: hasOtherFonts);
        for (final (left, column) in const [
          (5.0, 1), (7.0, 2), (17.0, 2), (19.0, 3), //
          // The tab is two characters wide.
          (35.0, 3), (37.0, 4), (53.0, 4), (55.0, 5),
        ]) {
          expect(
            line.getColumnAt(left, lastColumn: 5),
            column,
            reason: '$left, $hasOtherFonts',
          );
        }
        for (final column in const [1, 2, 3]) {
          final middle = (line.getLeft(column) + line.getLeft(column + 1)) / 2;
          expect(line.getColumnAt(middle, lastColumn: 5), column);
        }
      }
    });

    test('in front of or behind a full-width character by its half', () {
      final line = typeset(inputOf('\uff4dx', usesTwoCells: true));
      for (final (left, column) in const [
        (11.0, 1), (13.0, 2), (29.0, 2), (31.0, 3), //
      ]) {
        expect(line.getColumnAt(left, lastColumn: 3), column, reason: '$left');
      }
    });

    test('in front of or behind a letter with its accent', () {
      final line = typeset(inputOf('xe\u0301x'));
      expect(line.getColumnAt(17, lastColumn: 5), 2);
      expect(line.getColumnAt(19, lastColumn: 5), 4);
    });

    test('behind a character that has no width', () {
      final line = typeset(inputOf('é\u200Bab'));
      expect(leftsOf(line, 4), [
        for (final left in [0, 12, 12, 24, 36]) closeTo(left, 1e-3),
      ]);
      expect(line.getColumnAt(14, lastColumn: 5), 3);
    });

    test('in a text from right to left', () {
      final line = typeset(
        inputOf('\u05D0\u05D1\u05D2', containsRtl: true, direction: .rtl),
      );
      for (final (left, column) in const [
        (-9.0, 4), (5.0, 4), (7.0, 3), (17.0, 3), (31.0, 1), (50.0, 1), //
      ]) {
        expect(line.getColumnAt(left, lastColumn: 4), column, reason: '$left');
      }
    });

    test('where the engine parts a letter from its accents', () {
      final line = typeset(inputOf('xe\u0302\u0301\u0323x'));
      expect(leftsOf(line, 6), [
        for (final left in [0, 12, 12, 12, 12, 24, 36]) closeTo(left, 1e-3),
      ]);
      for (final (left, column) in const [
        (7.0, 2), (17.0, 2), (19.0, 6), (29.0, 6), (31.0, 7), //
      ]) {
        expect(line.getColumnAt(left, lastColumn: 7), column, reason: '$left');
      }
    });

    test('in a line from right to left with a button behind it', () {
      final line = typeset(
        inputOf('\u05D0' * 40, containsRtl: true, direction: .rtl, limit: 30),
      );
      for (var column = 1; column <= 31; column++) {
        expect(
          line.getColumnAt(line.getLeft(column) + 2, lastColumn: 31),
          column,
          reason: '$column',
        );
      }
    });

    test('in an empty line, and up to the last one', () {
      for (final isMonospace in [false, true]) {
        final line = typeset(inputOf('', isMonospace: isMonospace));
        expect(line.getColumnAt(30, lastColumn: 1), 1);
      }
      expect(typeset(inputOf('é\t')).getColumnAt(13, lastColumn: 1), 1);
      expect(typeset(inputOf('abcdef')).getColumnAt(70, lastColumn: 3), 3);
    });

    test('and looks only at the character that is there', () {
      final long = typeset(inputOf('é${'x' * 1000}'));
      for (var i = 0; i < 1001; i++) {
        expect(long.charactersAt(long.getLeft(i + 1) + 1), (
          start: i,
          end: i + 1,
        ));
      }
      expect(long.charactersAt(0), (start: 0, end: 1));
      final short = typeset(inputOf('éx'));
      expect(short.charactersAt(short.getLeft(3)), (start: 1, end: 2));
      final hebrew = typeset(
        inputOf('\u05D0' * 40, containsRtl: true, direction: .rtl, limit: 30),
      );
      for (var column = 2; column <= 31; column++) {
        final (:start, :end) = hebrew.charactersAt(hebrew.getLeft(column) + 1);
        expect(end - start, 1);
      }
    });

    test('without a layout of what is behind it', () {
      final text = 'x' * 2000;
      final computed = typeset(inputOf(text));
      expect(computed.getColumnAt(23000, lastColumn: 2001), 1918);
      expect(computed.laidOut, isEmpty);
      final measured = typeset(inputOf(text), hasOtherFonts: true);
      expect(measured.getColumnAt(5000, lastColumn: 2001), 418);
      expect(measured.laidOut, [0, 1]);
    });

    test('in the middle of many signs, whose run is divided', () {
      const size = 14.0;
      const cell = size * 0.6;
      final small = typesetterOf(fontOf(size));
      for (final (text, whitespace) in [
        ('=' * 9999, RenderWhitespace.none),
        ('=-' * 5000, RenderWhitespace.none),
        (' ' * 9999, RenderWhitespace.all),
        // Its places are asked from the engine.
        ('${'=' * 9999}é', RenderWhitespace.none),
      ]) {
        for (final hasOtherFonts in [false, true]) {
          final line = small.typeset(
            inputOf(text, spaceWidth: cell, whitespace: whitespace),
            hasOtherFonts: hasOtherFonts,
          );
          addTearDown(line.dispose);
          final reason = '${text.substring(0, 2)} $hasOtherFonts';
          for (final column in [1, 999, 1000, 1001, 1002, 5000, 5001, 9999]) {
            // In front of the middle of the character, and behind it
            for (final (place, found) in [(0.3, 0), (0.7, 1)]) {
              expect(
                line.getColumnAt(
                  (column - 1 + place) * cell,
                  lastColumn: text.length + 1,
                ),
                column + found,
                reason: '$reason $column $place',
              );
            }
          }
        }
      }
    });
  });

  test('keeps a picture of what is drawn a second time', () async {
    final line = typeset(inputOf('x' * 1100));
    final first = await drawLine(line, 400);
    expect(line.recorded, isEmpty);
    expect(await drawLine(line, 400), first);
    expect(line.recorded, [0]);
    expect(await drawLine(line, 400), first);

    // Another place of the same piece, and then another piece
    expect(await drawLine(line, 400, from: 6), isNot(first));
    expect(line.recorded, [0]);
    await drawLine(line, 400, from: 12000);
    expect(line.recorded, [0]);

    line.release(from: 12000, to: 12400);
    expect(line.recorded, isEmpty);
    expect(await drawLine(line, 400), first);
    expect(line.recorded, isEmpty);
  });

  test('draws the same again with other kinds of parts', () async {
    for (final input in [
      inputOf('\u6F22a\u6F22', usesTwoCells: true),
      inputOf(
        'a  \u05D0',
        tokens: [(1, 1), (3, 2), (4, 1)],
        isMonospace: false,
        containsRtl: true,
        whitespace: .all,
        decorations: const [LineDecoration(1, 1, 'before', .before)],
      ),
    ]) {
      final line = typeset(input);
      final first = await drawLine(line, 200);
      expect(first.any((color) => color != 0), true);
      expect(await drawLine(line, 200), first);
      expect(line.recorded, [0]);
      expect(await drawLine(line, 200), first);
    }
  });

  test('draws every piece of a line at its cells', () async {
    Future<void> expectEnd(RenderLineInput input) async {
      final line = typeset(input);
      expect(line.texts.length, greaterThan(1));
      final cells = input.lineContent.length;
      expect(line.getLeft(cells + 1), closeTo(12.0 * cells, 1e-3));
      final width = 12 * cells + 60;
      final colors = await drawLine(line, width);
      final last = [
        for (var i = 0; i < colors.length; i++)
          if (colors[i] >> 24 > 0x80) i % width,
      ].reduce((a, b) => a > b ? a : b);
      expect(last, inInclusiveRange(12 * cells - 6, 12 * cells));
    }

    // White space that is shown is a sign and a character without a width.
    await expectEnd(inputOf('${'ab cd ' * 60}x', whitespace: .all));
    // A decoration of nothing is a part without a character.
    await expectEnd(
      inputOf(
        '${'ab cd ' * 60}x',
        decorations: const [LineDecoration(1, 1, 'mtk5', .regular)],
      ),
    );
  });

  test('has places in an empty line with a decoration', () {
    for (final direction in <EditorTextDirection?>[null, .rtl]) {
      final line = typeset(
        inputOf(
          '',
          containsRtl: true,
          direction: direction,
          decorations: const [LineDecoration(1, 1, 'before', .before)],
        ),
      );
      expect(line.getLeft(1), closeTo(direction == null ? 40 : 0, 1e-3));
    }
  });

  test('has all of a joined character for a part of it', () {
    // The second letter has a mark.
    final line = typeset(
      inputOf('\u05D2\u05D1\u05B8\u05D0', containsRtl: true),
    );
    void expectPlace(int from, int to, double left, double width) {
      final extent = line.getExtents(from, to).single;
      expect(extent.left, closeTo(left, 1e-3), reason: '$from to $to');
      expect(extent.width, closeTo(width, 1e-3), reason: '$from to $to');
    }

    expectPlace(2, 3, 12, 12);
    expectPlace(3, 4, 12, 12);
    expectPlace(2, 4, 12, 12);
    expectPlace(1, 3, 12, 24);
    expectPlace(3, 5, 0, 24);
    expectPlace(1, 5, 0, 36);
    // As in a browser, a place inside is that of its left side.
    expect(line.getLeft(3), closeTo(12, 1e-3));
  });

  test('has the left one of two places where the direction changes', () {
    // As Chrome has them.
    final first = typeset(inputOf('(\u05D1', containsRtl: true));
    expect(first.getLeft(2), closeTo(12, 1e-3));
    final second = typeset(inputOf('\u05D1a', containsRtl: true));
    expect(second.getLeft(2), closeTo(0, 1e-3));

    // In a line from right to left, where the end has only one place
    final third = typeset(inputOf('a\u05D1', direction: .rtl));
    expect(third.getLeft(2), closeTo(12, 1e-3));
    final fourth = typeset(
      inputOf('\u05D1a', containsRtl: true, direction: .rtl),
    );
    expect(fourth.getLeft(3), closeTo(12, 1e-3));
  });

  test('has the text behind white space of which a part is in a range', () {
    final line = typeset(
      inputOf(
        '\u05D0  ab',
        tokens: [(1, 1), (3, 2), (5, 1)],
        isMonospace: false,
        containsRtl: true,
        whitespace: .all,
      ),
    );
    final (:left, :width) = line.getExtents(3, 5).single;
    expect(left, closeTo(24, 1e-3));
    expect(width, closeTo(24, 1e-3));
  });

  test('has the end in front of what stands behind it, also turned', () {
    final line = typeset(
      inputOf(
        'ab',
        direction: .rtl,
        decorations: const [LineDecoration(3, 3, 'after', .after)],
      ),
    );
    // What stands behind the text is on its left, 30 wide.
    expect(leftsOf(line, 2), [
      for (final left in [30, 42, 30]) closeTo(left, 1e-3),
    ]);
  });

  test('has the places in white space beside text from right to left', () {
    LineText create(String text, {EditorTextDirection? direction}) => typeset(
      inputOf(
        text,
        // White space has a width of its own in a token of its own.
        tokens: [
          for (final match in RegExp(r' +|[^ ]+').allMatches(text))
            (match.end, text[match.start] == ' ' ? 2 : 1),
        ],
        isMonospace: false,
        containsRtl: true,
        whitespace: .all,
        direction: direction,
      ),
    );
    final line = create('    \u05D0\u05D1\u05D2');
    expect(leftsOf(line, 4), [
      for (final left in [0, 12, 24, 36, 84]) closeTo(left, 1e-3),
    ]);
    Matcher places(double left, double width) => isA<List<HorizontalExtent>>()
        .having((it) => it.single.left, 'left', closeTo(left, 1e-3))
        .having((it) => it.single.width, 'width', closeTo(width, 1e-3));
    expect(line.getExtents(1, 3), places(0, 24));
    expect(line.getExtents(2, 4), places(12, 24));
    expect(line.getExtents(1, 5), places(0, 48));
    expect(line.getExtents(3, 8), places(24, 60));
    expect(line.getExtents(2, 5), places(12, 36));

    // It runs to the left like its line.
    final turned = create('\u05D0\u05D1    \u05D2', direction: .rtl);
    expect(leftsOf(turned, 7), [
      for (final left in [84, 72, 60, 48, 36, 24, 12, 0]) closeTo(left, 1e-3),
    ]);
    expect(turned.getExtents(4, 6), places(24, 24));
    expect(turned.getExtents(1, 5), places(36, 48));
    expect(turned.getExtents(5, 8), places(0, 36));
    expect(turned.getExtents(3, 7), places(12, 48));
    // Not the place where the white space begins, which is on the other side.
    final mixed = create('ab  \u05D0', direction: .rtl);
    expect(mixed.getExtents(2, 3), places(48, 12));
    expect(mixed.getExtents(2, 4), hasLength(2));
  });

  test('has the button on the left of a line from right to left', () async {
    final line = typeset(
      inputOf(
        '\u05D0\u05D1\u05D2\u05D3\u05D4',
        containsRtl: true,
        direction: .rtl,
        limit: 2,
      ),
    );
    final button = paragraphOf('Show more (3 chars)').maxIntrinsicWidth + 10;
    expect(line.width, closeTo(button + 24, 1e-3));
    expect(leftsOf(line, 2), [
      for (final left in [24, 12, 0]) closeTo(button + left, 1e-3),
    ]);
    final (:left, :width) = line.getExtents(1, 3).single;
    expect(left, closeTo(button, 1e-3));
    expect(width, closeTo(24, 1e-3));
    final colors = await drawLine(line, button.ceil() + 24);
    int at(int x) => colors[(button.ceil() + 24) * 20 + x];
    expect([at(0), at(2)], [0xFF0000FF, 0xFF00FF00]);
    expect(at(button.ceil() + 1), isNot(0xFF00FF00));
  });

  test('has the color of a class that wins against all others', () async {
    Future<Uint32List> look(List<LineDecoration> decorations) => drawLine(
      typeset(inputOf('HH', tokens: [(2, 10)], decorations: decorations)),
      24,
    );
    final plain = await look(const []);
    expect(plain, contains(0xFFFF0000));
    expect(
      await look(const [
        LineDecoration(1, 3, 'mtk3', .regular),
        LineDecoration(1, 3, 'mtk9', .regular),
      ]),
      plain,
    );
  });

  test('stops at the limit and says how much is left out', () {
    final text = 'x' * 700;
    final line = typeset(inputOf(text, limit: 600));
    final note = paragraphOf('Show more (100 chars)').maxIntrinsicWidth;
    expect(line.getLeft(601), closeTo(7200, 1e-3));
    // With a margin of 4 pixels and a border of 1
    expect(line.width, closeTo(7200 + note + 10, 0.1));
  });

  test('has the places behind an accent', () {
    // Two characters in one cell
    final line = typeset(inputOf('a\u0301x'));
    expect(line.getLeft(3), closeTo(12, 1e-3));
    expect(line.width, closeTo(24, 1e-3));
  });

  test('has several places where the direction changes', () {
    // Three letters from right to left between two from left to right
    final line = typeset(
      inputOf(
        'a\u05D0\u05D1\u05D2b',
        containsRtl: true,
        tokens: [(1, 1), (4, 2), (5, 1)],
      ),
    );
    final [start, first, _, _, end, last] = leftsOf(line, 5);
    expect(start, 0);
    expect(first, greaterThan(end - 1e-3));
    expect(last, closeTo(line.width, 1e-3));
    expect(line.getExtents(1, 6), [(left: 0.0, width: line.width)]);
    expect(line.getExtents(1, 3), hasLength(2));
    expect(line.getExtents(2, 2), [(left: first, width: 0.0)]);
  });

  test('has no place without a width where the direction changes', () {
    // The bracket behind the text from right to left is a part of its own.
    final line = typeset(
      inputOf(
        'x \u05E9\u05DC\u05D5\u05DD) y',
        containsRtl: true,
        tokens: [(6, 1), (7, 2), (9, 1)],
      ),
    );
    for (final column in [4, 5, 6]) {
      final (:left, :width) = line.getExtents(column, 7).single;
      expect(left, closeTo(24, 1e-3));
      expect(left + width, closeTo(line.getLeft(column), 1e-3));
    }
  });

  group('PartStyle', () {
    // Each has something else
    const styles = [
      PartStyle(),
      PartStyle(color: _kRed),
      PartStyle(background: _kRed),
      PartStyle(border: _kRed),
      PartStyle(isBold: true),
      PartStyle(isItalic: true),
      PartStyle(isUnderlined: true),
      PartStyle(isStruckThrough: true),
      PartStyle(emptyWidth: 5),
    ];

    test('has no width by itself', () {
      expect(const PartStyle().emptyWidth, 0);
    });

    test('is the same when all of it is the same', () {
      for (final (i, a) in styles.indexed) {
        for (final (j, b) in styles.indexed) {
          final copy = b.merge(const PartStyle());
          expect(a == copy, i == j, reason: '$i, $j');
          expect(a.hashCode == copy.hashCode, i == j, reason: '$i, $j');
        }
      }
    });

    test('has what is added, and else what it had', () {
      const all = PartStyle(
        color: _kGreen,
        background: _kGreen,
        border: _kGreen,
        isBold: true,
        isItalic: true,
        isUnderlined: true,
        isStruckThrough: true,
        emptyWidth: 7,
      );
      for (final style in styles) {
        expect(const PartStyle().merge(style), style);
        expect(style.merge(all), all);
      }
      expect(
        styles.fold(all, (style, added) => style.merge(added)),
        const PartStyle(
          color: _kRed,
          background: _kRed,
          border: _kRed,
          isBold: true,
          isItalic: true,
          isUnderlined: true,
          isStruckThrough: true,
          emptyWidth: 7,
        ),
      );
    });
  });

  test('puts parts together that look the same', () {
    String runs(String text, List<(int, int)> tokens) =>
        typeset(inputOf(text, tokens: tokens)).texts.single.join('|');

    const space = '\u00A0';
    expect(runs('abcd', [(1, 1), (2, 4), (4, 1)]), 'abcd');
    expect(runs('abcd', [(1, 1), (2, 2), (4, 3)]), 'a|b|cd');
    // Nobody sees the color of white space.
    expect(runs('a b', [(1, 2), (2, 1), (3, 2)]), 'a${space}b');
    expect(runs('a b', [(1, 2), (2, 1), (3, 3)]), 'a$space|b');
    expect(runs('  b', [(1, 1), (2, 2), (3, 3)]), '$space${space}b');
    expect(runs('  bc', [(1, 1), (2, 2), (3, 3), (4, 1)]), '$space${space}b|c');
    expect(runs('b  c', [(1, 1), (2, 2), (3, 3), (4, 3)]), 'b$space$space|c');
    // But a line below it, or how wide it is
    for (final token in [5, 6, 7, 8, 9]) {
      expect(runs('a b', [(1, 1), (2, token), (3, 1)]), 'a|$space|b');
      expect(runs(' b', [(1, 1), (2, token)]), '$space|b', reason: '$token');
      expect(
        runs('a b', [(1, token), (2, token), (3, 1)]),
        'a$space|b',
        reason: '$token',
      );
    }
  });

  group('divides a line', () {
    List<int> lengths(RenderLineInput input) => [
      for (final texts in typeset(input).texts) texts.join().length,
    ];

    void check(String text, List<int> expected) =>
        expect(lengths(inputOf(text)), expected, reason: text.substring(190));

    test('from 200 characters on behind white space', () {
      check('${'a' * 199} bb', [200, 2]);
      check('${'a' * 198} bbb', [202]);
      check('${'a' * 200} b b', [201, 3]);
      check('a ' * 300, [200, 200, 200]);
      // Not in front of a mark that joins it
      check('${'a' * 199} \u02FF', [200, 1]);
      check('${'a' * 199} \u0300', [201]);
      check('${'a' * 199} 漢', [200, 1]);
      check('${'a' * 199} \u3099', [201]);
    });

    test('from 200 characters on between full-width characters', () {
      check('漢' * 200, [200]);
      check('漢' * 401, [200, 200, 1]);
      check('${'漢' * 200}a漢漢', [202, 1]);
      check('${'漢' * 199}a漢漢', [201, 1]);
      for (final mark in ['\u302A', '\u302F', '\u3099', '\u309A']) {
        check('${'漢' * 200}$mark', [201]);
      }
      for (final sign in ['\u3029', '\u3030', '\u3098', '\u309B']) {
        check('${'漢' * 200}$sign', [200, 1]);
      }
    });

    test('from 400 characters on beside letters and digits', () {
      check('x' * 400, [400]);
      check('x' * 801, [400, 400, 1]);
      // With ligatures it is one part, which is divided several times.
      expect(lengths(inputOf('x' * 801, hasLigatures: true)), [400, 400, 1]);
      for (final char in '09AZaz'.split('')) {
        check('${'-' * 400}$char-', [400, 2]);
        check('${'-' * 399}$char-', [400, 1]);
        check('${'-' * 398}$char--', [401]);
      }
      for (final char in '/:@[`{'.split('')) {
        check('${'-' * 399}$char$char-', [402]);
      }
      check('${'-' * 399}éa', [401]);
      check('${'-' * 399}aé', [401]);
      for (final text in ['\u007Fa', 'a\u007F']) {
        expect(lengths(inputOf('${'-' * 399}$text', showsControls: false)), [
          401,
        ]);
      }
    });

    test('from 400 characters on between two signs that no font joins', () {
      const signs = '()[]{},;\'"';
      for (final (i, sign) in signs.split('').indexed) {
        final other = signs[(i + 1) % signs.length];
        check('${'-' * 399}$sign$other-', [400, 2]);
        check('${'-' * 398}$sign$other--', [402]);
        check('${'-' * 399}$sign$sign-', [402]);
        check('${'-' * 399}$sign--', [402]);
        check('${'-' * 400}$sign-', [402]);
      }
      // A font can join any other with one of them.
      for (final sign in r'!#$%&*+-./:<=>?@\^_`|~'.split('')) {
        check('${'-' * 399}[$sign-', [402]);
        check('${'-' * 399}$sign]-', [402]);
      }
    });

    test('from 200 characters on behind shown white space', () {
      List<int> shown(String text, {int tabSize = 2}) =>
          lengths(inputOf(text, whitespace: .all, tabSize: tabSize));
      // With the character behind it that has no width
      expect(shown(' ' * 250), [200, 200, 100]);
      expect(shown('${'-' * 199} b'), [201, 1]);
      expect(shown('\t' * 250), [200, 200, 100]);
      expect(shown(' \t' * 100, tabSize: 1), [200, 100]);
      // One of the text itself, where fonts join what is around it
      expect(lengths(inputOf('${'a' * 199}!\u200C=')), [202]);
    });

    test('from 1000 characters on between any two of ASCII', () {
      check('=' * 1000, [1000]);
      check('=' * 2001, [1000, 1000, 1]);
      expect(lengths(inputOf('=' * 2001, hasLigatures: true)), [1000, 1000, 1]);
      check('=-' * 600, [1000, 200]);
      check('${'=' * 1000}\u0300', [1001]);
      check('${'=' * 999}\u0300==', [1001, 1]);
      for (final text in ['\u007F=', '=\u007F']) {
        expect(lengths(inputOf('${'=' * 999}$text', showsControls: false)), [
          1001,
        ]);
      }
    });

    test('from 1000 characters on beside the signs for a tab', () {
      for (final hasSmallArrow in [true, false]) {
        // Each takes one cell, so that nothing else is behind it.
        List<int> shown(String text) => lengths(
          inputOf(
            text,
            whitespace: .all,
            tabSize: 1,
            hasSmallArrow: hasSmallArrow,
          ),
        );
        expect(shown('\t' * 1001), [1000, 1]);
        expect(shown('=\t' * 501), [1000, 2]);
        expect(shown('\t=' * 501), [1000, 2]);
      }
    });

    test('but not as one of ASCII with another character', () {
      List<int> of(String text, {bool hasLigatures = false}) =>
          lengths(inputOf(text, hasLigatures: hasLigatures));
      expect(of('${'=' * 999}\u{1F600}'), [1001]);
      expect(of('${'=' * 1000}\u0300'), [1001]);
      expect(of('${'a' * 199} \u0301x'), [202]);
      expect(of('${'a' * 196} \u05D0\u05D1 \u05D2'), [201]);
      expect(of('${'a' * 199}!\u200C=', hasLigatures: true), [202]);
    });

    test('so that no part is long in a line whose places are computed', () {
      const signs = '\t\r !"#\$%&\'()*+,-./09:;<=>?@AZ[\\]^_`az{|}~';
      for (final (i, sign) in signs.split('').indexed) {
        for (final other in signs.split('').skip(i)) {
          for (final (tabSize, hasSmallArrow) in [
            (1, true),
            (1, false),
            (2, true),
            (3, true),
          ]) {
            final pieces = [
              for (final texts in typeset(
                inputOf(
                  '$sign$other' * 1100,
                  whitespace: .all,
                  tabSize: tabSize,
                  hasSmallArrow: hasSmallArrow,
                ),
              ).texts)
                texts.join(),
            ];
            final reason = jsonEncode([sign, other, tabSize, hasSmallArrow]);
            expect(
              pieces.map((it) => it.length).reduce(math.max),
              lessThanOrEqualTo(1001),
              reason: reason,
            );
            expect(
              pieces.where((it) => it.startsWith('\u200C')),
              isEmpty,
              reason: reason,
            );
          }
        }
      }
    });

    test('also where a part of it begins', () {
      List<int> parts(String text, int end) =>
          lengths(inputOf(text, tokens: [(end, 1), (text.length, 2)]));
      expect(parts('${'a' * 199} bb', 200), [200, 2]);
      expect(parts('${'a' * 200} b', 200), [201, 1]);
      expect(parts('${'a' * 300}bb', 300), [302]);
      expect(parts('x' * 402, 400), [400, 2]);
      expect(parts('x' * 402, 399), [400, 2]);
    });

    test('in front of what has a width of its own', () {
      List<int> cells(String text, {bool containsRtl = false}) =>
          lengths(inputOf(text, usesTwoCells: true, containsRtl: containsRtl));
      expect(cells('${'a' * 199}漢b'), [200, 1]);
      expect(cells('${'a' * 198}漢bb'), [201]);
      expect(cells('${'a' * 200}漢b'), [200, 2]);
      expect(cells('漢' * 401), [200, 200, 1]);
      expect(cells('${'a' * 200}漢b', containsRtl: true), [202]);
    });

    test('but not one with characters from right to left', () {
      expect(lengths(inputOf('x' * 900, containsRtl: true)), [900]);
    });
  });

  test('lays out only what is drawn', () async {
    // Five pieces of 4800 pixels
    final text = 'x' * 2000;
    LineText line = typeset(inputOf(text));
    Future<void> draw(double from, double to) =>
        drawLine(line, (to - from).round(), from: from);

    for (final (from, to, expected) in [
      (0.0, 100.0, [0]),
      (4000.0, 4800.0, [0]),
      (4000.0, 4801.0, [0, 1]),
      (4799.0, 5000.0, [0, 1]),
      (4800.0, 5000.0, [1]),
      (23000.0, 23900.0, [4]),
    ]) {
      line = typeset(inputOf(text));
      await draw(from, to);
      expect(line.laidOut, expected, reason: '$from, $to');
    }
    // What is before has to be measured in other fonts, and what is behind it
    // does not.
    line = typeset(inputOf(text), hasOtherFonts: true);
    await draw(0, 100);
    expect(line.laidOut, [0]);
    expect(line.isWidthKnown, false);
    await draw(5000, 5100);
    expect(line.laidOut, [0, 1]);
    expect(line.isWidthKnown, false);
    // Nor is what was only measured kept.
    expect(line.width, closeTo(24000, 2000 * _kErrorOfCharacter));
    expect(line.laidOut, [0, 1]);
    expect(line.isWidthKnown, true);
    for (var i = 2; i < 5; i++) {
      await draw(4800.0 * i, 4800.0 * i + 10);
    }
    expect(line.laidOut, [0, 1, 2, 3, 4]);

    // Of two pieces too, but what is one piece is drawn anyway.
    final two = typeset(inputOf('x' * 500), hasOtherFonts: true);
    await drawLine(two, 100);
    expect(two.width, closeTo(6000, 500 * _kErrorOfCharacter));
    expect(two.laidOut, [0]);
    final one = typeset(inputOf('abc'), hasOtherFonts: true);
    expect(one.width, closeTo(36, 1e-2));
    expect(one.laidOut, [0]);

    // It keeps what is as far away as the view is wide.
    final second = line.getLeft(401);
    line.release(from: second + 400, to: second + 800);
    expect(line.laidOut, [0, 1]);
    line.getLeft(1999);
    line.release(from: second + 401, to: second + 800);
    expect(line.laidOut, [1]);
    expect(line.width, closeTo(24000, 2000 * _kErrorOfCharacter));
    expect(line.laidOut, [1]);

    line = typeset(inputOf(text));
    for (var i = 0; i < 5; i++) {
      await draw(4800.0 * i, 4800.0 * i + 10);
    }
    line.release(from: 4400, to: 4600);
    expect(line.laidOut, [0, 1]);
    line.release(from: 4400, to: 4599);
    expect(line.laidOut, [0]);
    line.release(from: 23990, to: 24000);
    expect(line.laidOut, isEmpty);
    for (var i = 0; i < 5; i++) {
      await draw(4800.0 * i, 4800.0 * i + 10);
    }
    line.release(from: 23990, to: 24000);
    expect(line.laidOut, [4]);

    // Also one of two pieces
    line = typeset(inputOf('x' * 500));
    await draw(0, 6000);
    line.release(from: 5900, to: 6000);
    expect(line.laidOut, [1]);

    // A short one stays.
    line = typeset(inputOf('abc'));
    await draw(0, 50);
    line.release(from: 5000, to: 5010);
    expect(line.laidOut, [0]);
  });

  group('takes over widths', () {
    /// Words that all are others, with [added] in front of the one at [at].
    String textOf({int at = 0, String added = '', String end = ''}) => [
      for (var i = 0; i < 400; i++) '${i == at ? added : ''}Việt${1000 + i}',
      end,
    ].join(' ');

    /// The pieces of [input] whose width is known when it takes the place of
    /// [old], and is measured unless [isMeasured] is false.
    List<int> reused(
      RenderLineInput old,
      RenderLineInput input, {
      LineTypesetter? newTypesetter,
      bool isMeasured = true,
    }) {
      final before = typeset(old);
      if (isMeasured) {
        before.width;
      }
      final line = (newTypesetter ?? typesetter).typeset(
        input,
        hasOtherFonts: false,
      )..reuseWidths(before);
      addTearDown(line.dispose);
      final result = line.measured;
      expect(line.laidOut, isEmpty);
      final fresh = typeset(input)..width;
      expect(line.width, fresh.width);
      expect(line.lefts, fresh.lefts);
      return result;
    }

    List<int> range(int from, int to) => [for (var i = from; i < to; i++) i];

    test('of what is before and behind a change', () {
      final old = inputOf(textOf());
      // Each has 22 words and 198 characters, or one word more.
      final count = typeset(old).texts.length;
      expect(count, greaterThan(15));

      expect(reused(old, old), range(0, count));
      expect(reused(old, inputOf(textOf(added: 'a'))), range(1, count));
      expect(reused(old, inputOf(textOf(at: 100, added: 'a'))), [
        ...range(0, 4),
        ...range(5, count),
      ]);
      expect(reused(old, inputOf(textOf(end: 'a'))), range(0, count - 1));
      // The last piece begins as before, but is shorter.
      final text = textOf();
      final shorter = inputOf(text.substring(0, text.length - 5));
      expect(reused(old, shorter), range(0, count - 1));
      expect(reused(shorter, old), range(0, count - 1));
      // The line gets longer, or shorter, by whole pieces.
      final piece = typeset(old).texts[3].join();
      final longer = inputOf(
        textOf(at: 100, added: piece.replaceAll('\u00A0', ' ')),
      );
      expect(reused(old, longer).length, greaterThanOrEqualTo(count - 2));
      expect(reused(longer, old).length, greaterThanOrEqualTo(count - 2));
      expect(reused(old, inputOf(textOf().replaceAll('i', 'í'))), isEmpty);
      // Only what is known
      expect(reused(old, old, isMeasured: false), isEmpty);
    });

    test('where whole pieces come or go', () {
      // Each piece has 200 characters and ends with a space.
      final parts = [
        for (final letter in ['a', 'b', 'c', 'd']) 'Việ$letter ' * 40,
      ];
      RenderLineInput line(List<int> indexes) =>
          inputOf(indexes.map((i) => parts[i]).join());
      expect(typeset(line([0, 1, 2, 3])).texts, hasLength(4));
      expect(reused(line([0, 1, 2]), line([0, 1, 2, 3])), [0, 1, 2]);
      expect(reused(line([0, 1, 2, 3]), line([0, 1, 2])), [0, 1, 2]);
      expect(reused(line([0, 1, 2, 3]), line([1, 2, 3])), [0, 1, 2]);
      expect(reused(line([0, 1, 2, 3]), line([0, 3])), [0, 1]);
      expect(reused(line([0, 1]), line([0, 1])), [0, 1]);
      expect(reused(line([0, 1]), line([0, 2])), [0]);
    });

    test('but not where the room of a decoration comes or goes', () {
      // Each piece has 200 characters and ends with a space.
      final text = 'Việt ' * 160;
      final plain = inputOf(text);
      for (final column in [401, 411]) {
        final input = inputOf(
          text,
          decorations: [LineDecoration(column, column, 'before', .before)],
        );
        for (final (old, line) in [(plain, input), (input, plain)]) {
          final known = reused(old, line);
          expect(known, containsAll([0, 1]), reason: '$column');
          expect(known, isNot(contains(2)), reason: '$column');
        }
      }
    });

    test('and then knows that of the whole line', () {
      final before = typeset(inputOf(textOf()))..width;
      final same = typeset(inputOf(textOf()))..reuseWidths(before);
      expect(same.isWidthKnown, true);
      expect(same.lefts, before.lefts);

      final changed = typeset(inputOf(textOf(at: 100, added: 'a')))
        ..reuseWidths(before);
      expect(changed.isWidthKnown, false);
      expect(changed.lefts, hasLength(5));
      // To know where the next one begins, the changed one has to be measured,
      // and that is all.
      changed.getLeft(1100);
      expect(changed.isWidthKnown, true);
      expect(
        changed.width,
        typeset(inputOf(textOf(at: 100, added: 'a'))).width,
      );
    });

    test('where only colors are others', () {
      final text = textOf();
      final old = inputOf(text);
      final count = typeset(old).texts.length;
      List<(int, int)> tokens(int length, List<int> classes) => [
        for (var i = 0; i * length < text.length; i++)
          (
            math.min((i + 1) * length, text.length),
            classes[i % classes.length],
          ),
      ];
      final colored = inputOf(text, tokens: tokens(7, [1, 2, 3, 5, 8, 9]));
      final other = inputOf(text, tokens: tokens(11, [3, 1, 2]));
      expect(reused(old, colored), range(0, count));
      expect(reused(colored, old), range(0, count));
      expect(reused(colored, other), range(0, count));
    });

    test('but not where the font of a character is another one', () {
      final text = textOf();
      final old = inputOf(text);
      final count = typeset(old).texts.length;
      for (final token in [6, 7]) {
        final input = inputOf(
          text,
          tokens: [(1000, 1), (1001, token), (text.length, 1)],
        );
        final expected = [...range(0, 4), ...range(5, count)];
        expect(reused(old, input), expected);
        expect(reused(input, old), expected);
      }
    });

    test('but not where a tab is as wide as before no more', () {
      // The engine is asked for the text, but a tab gets a width.
      RenderLineInput input(String start, {int tabSize = 4}) => inputOf(
        '$start${'Việt\tNam ' * 200}',
        isMonospace: false,
        tabSize: tabSize,
      );
      final old = input('');
      final count = typeset(old).texts.length;
      expect(reused(old, old), range(0, count));
      expect(reused(old, input('', tabSize: 3)), isEmpty);
      // One column further the first tab is narrower.
      expect(reused(old, input('a')), isNot(contains(0)));
    });

    test('but not where the room of a decoration is another one', () {
      final text = textOf();
      RenderLineInput input(String className) => inputOf(
        text,
        decorations: [LineDecoration(1000, 1000, className, .before)],
      );
      final count = typeset(input('before')).texts.length;
      expect(reused(input('before'), input('before')), range(0, count));
      expect(reused(input('before'), input('after')), [
        ...range(0, 4),
        ...range(5, count),
      ]);
    });

    test('but not from a line in another font', () {
      final input = inputOf(textOf());
      final all = range(0, typeset(input).texts.length);
      LineTypesetter create(FontInfo font, {FontWidths? widths}) =>
          LineTypesetter(
            font: font,
            defaultStyle: const PartStyle(color: _kRed),
            styleOf: _styleOf,
            widths: widths,
          );
      final sameFont = create(font, widths: typesetter.widths);
      expect(reused(input, input, newTypesetter: sameFont), all);

      final before = typeset(input)..width;
      final large = create(fontOf(24)).typeset(input, hasOtherFonts: false)
        ..reuseWidths(before);
      addTearDown(large.dispose);
      expect(large.measured, isEmpty);
      expect(large.width, greaterThan(before.width * 1.19));
    });

    test(
      'but not where nothing has to be measured, or everything is drawn',
      () {
        final long = inputOf(textOf());
        final ascii = inputOf('x' * 1000);
        expect(typeset(ascii).measured, isEmpty);
        final grid = typeset(ascii)
          ..reuseWidths(typeset(ascii, hasOtherFonts: true)..width);
        expect(grid.measured, isEmpty);
        final short = inputOf('Việt');
        final line = typeset(short)..reuseWidths(typeset(short)..width);
        expect(line.measured, isEmpty);
        expect(line.width, closeTo(48, 1e-2));
        expect(reused(short, long), isEmpty);
      },
    );
  });

  group('adds up the widths of letters', () {
    /// How far the end of a line of 10000 characters may be from where the engine
    /// has it, in pixels. The engine adds up in 32 bits, and is itself 0.42 off with
    /// the sizes here on macOS; elsewhere it rounds otherwise. What is computed is
    /// not: the tests check it against the font too, and a known input of the
    /// comparison has the same width to scroll as VS Code.
    const tolerance = 0.7;

    /// 10000 characters of [words].
    String textOf(List<String> words) {
      final random = math.Random(1);
      final text = StringBuffer();
      while (text.length < 10000) {
        text.write('${words[random.nextInt(words.length)]} ');
      }
      return '$text'.substring(0, 10000);
    }

    /// The pieces of [input] whose width is known without a layout.
    ({LineText line, List<int> computed}) compute(
      RenderLineInput input, {
      LineTypesetter? newTypesetter,
      bool hasOtherFonts = false,
    }) {
      final line = (newTypesetter ?? typesetter).typeset(
        input,
        hasOtherFonts: hasOtherFonts,
      )..computeWidths();
      addTearDown(line.dispose);
      expect(line.laidOut, isEmpty);
      return (line: line, computed: line.measured);
    }

    final vietnamese = [
      'Người ta không thể đi hết một con đường mà chẳng biết nó dẫn tới đâu',
      'const giá_trị = (tiếng === "Việt") ? a[i] : {b => c};',
      'ĂẰẮẲẴẶ ÂẦẤẨẪẬ ĐÊỀẾỂỄỆ ÔỒỐỔỖỘ ƠỜỚỞỠỢ ƯỪỨỬỮỰ ỲÝỶỸỴ',
      'aàáảãạăằắẳẵặâầấẩẫậđeèéẻẽẹêềếểễệiìíỉĩịoòóỏõọôồốổỗộơờớởỡợuùúủũụưừứửữựyỳýỷỹỵ',
    ].expand((text) => text.split(' ')).toList();
    final others = 'Größe naïve Łódź Ünïcödé αβγδ εζηθ Привет мир ёжик'.split(
      ' ',
    );

    for (final (name, words) in [
      ('Vietnamese', vietnamese),
      ('other letters', others),
    ]) {
      test('of $name, as the engine has them', () {
        for (final size in const <double>[
          11,
          13,
          14,
          15.5,
          20,
          24.9999,
          // The font says 9.259 for a character of 9.25915.
          15.43192,
        ]) {
          final font = fontOf(size);
          final typesetter = typesetterOf(font);
          final text = textOf(words);
          for (final token in const [1, 6, 7]) {
            final input = inputOf(
              text,
              tokens: [(text.length, token)],
              spaceWidth: font.spaceWidth,
            );
            final (:line, :computed) = compute(
              input,
              newTypesetter: typesetter,
            );
            expect(computed, hasLength(line.texts.length));
            expect(line.isWidthKnown, true);
            final measured = typesetter.typeset(input, hasOtherFonts: false);
            addTearDown(measured.dispose);
            expect(measured.width, closeTo(line.width, tolerance));
            // On Linux the engine rounds the size of the font.
            if (!Platform.isLinux) {
              expect(line.width, closeTo(10000 * 0.6 * size, 0.1));
            }
            expect(measured.measured, hasLength(computed.length));
            for (final (i, left) in line.lefts.indexed) {
              expect(measured.lefts.elementAt(i), closeTo(left, tolerance));
            }
          }
        }
      });
    }

    test('at sizes with which the engine rounds each one differently', () {
      final text = List.filled(100, 'Việt Nam').join(' ');
      for (final size in const [7.8, 15.3, 34.5, 35.0]) {
        final typesetter = typesetterOf(fontOf(size));
        for (final token in const [1, 6, 7]) {
          final (:line, :computed) = compute(
            inputOf(text, tokens: [(text.length, token)]),
            newTypesetter: typesetter,
          );
          expect(computed, hasLength(line.texts.length), reason: '$size');
          // On Linux the engine rounds the size of the font.
          if (!Platform.isLinux) {
            expect(line.width, closeTo(text.length * 0.6 * size, 0.1));
          }
        }
      }
    });

    test('but only of the pieces that have no other character', () {
      final text = List.filled(100, 'Việt Nam').join(' ');
      final count = typeset(inputOf(text)).texts.length;
      expect(count, 5);
      // An arrow that the font lacks can change with what is beside it. A mark of
      // its own has no width.
      for (final other in [
        '\u0001',
        '\u007F',
        '→',
        '×',
        '÷',
        'e\u0301',
        '中',
        '\u200B',
        'ร',
        '😀',
      ]) {
        final input = inputOf(
          text.replaceRange(300, 301, other),
          showsControls: false,
        );
        final (:line, :computed) = compute(input);
        expect(computed, isNot(contains(1)), reason: other);
        expect(computed, contains(0), reason: other);
        expect(
          line.width,
          closeTo(typeset(input).width, count * 200 * _kErrorOfCharacter),
        );
      }
    });

    test('also of two pieces, and with a character in front', () {
      final text = List.filled(35, 'Việt Nam').join(' ');
      expect(compute(inputOf(text)).computed, [0, 1]);
      final (:line, :computed) = compute(inputOf('→$text'));
      expect(line.texts, hasLength(2));
      expect(computed, [1]);
    });

    test('and has the place of a piece behind them', () {
      final text = List.filled(100, 'Việt Nam').join(' ');
      final (:line, :computed) = compute(
        inputOf(text.replaceRange(650, 651, '→').replaceRange(850, 851, '→')),
      );
      expect(line.texts, hasLength(5));
      expect(computed, [0, 1, 2]);
      expect(line.lefts, hasLength(4));
    });

    test('but not where the font has other widths', () {
      final text = List.filled(100, 'Việt Nam').join(' ');
      expect(compute(inputOf(text)).computed, hasLength(5));
      expect(compute(inputOf(text, isMonospace: false)).computed, isEmpty);
      expect(compute(inputOf(text), hasOtherFonts: true).computed, isEmpty);
      // It is computed otherwise, so that nothing has to be kept.
      expect(compute(inputOf('x' * 1000)).computed, isEmpty);
      expect(compute(inputOf('Việt')).computed, isEmpty);
    });

    test('but not of a letter that is wider or narrower', () async {
      final text = [
        ...List.filled(100, 'Nam'),
        ...List.filled(100, 'Việt'),
        ...List.filled(100, 'Nám'),
      ].join(' ');
      // One of 601 is 0.008 pixels wider than the others, and 10000 of them 80.
      for (final width in const [1000, 599, 601, 600]) {
        final family = 'Test $width';
        await loadTestFontWithWidth(family, letter: 'ệ', width: width);
        final font = fontOf(8, family: family);
        expect(font.isMonospace, true);
        final typesetter = typesetterOf(font);
        final (:line, :computed) = compute(
          inputOf(text),
          newTypesetter: typesetter,
        );
        final all = [for (var i = 0; i < line.texts.length; i++) i];
        final other = [
          for (final (i, texts) in line.texts.indexed)
            if (!texts.join().contains('ệ')) i,
        ];
        expect(other.length, inExclusiveRange(2, all.length - 1));
        expect(computed, width == 600 ? all : other);
        expect(
          line.width,
          closeTo(text.length * 4.8 + 100 * (width - 600) * 0.008, tolerance),
        );
      }
    });

    test('only where all of ASCII is as wide', () async {
      final text = List.filled(100, 'Việt @ Nam').join(' ');
      for (final wideToken in const [1, 6]) {
        final family = 'Test wide $wideToken';
        await loadTestFontWithWidth(
          family,
          letter: '@',
          width: 1200,
          isBold: wideToken == 6,
        );
        final font = fontOf(20, family: family);
        // It does not look at this sign.
        expect(font.isMonospace, true);
        final typesetter = typesetterOf(font);
        for (final token in const [1, 6]) {
          final isWide = token == wideToken || wideToken == 1;
          final (:line, :computed) = compute(
            inputOf(text, tokens: [(text.length, token)]),
            newTypesetter: typesetter,
          );
          expect(computed, hasLength(isWide ? 0 : line.texts.length));
          expect(
            line.width,
            closeTo(text.length * 12 + (isWide ? 1200 : 0), tolerance),
          );
        }
      }
    });

    test('but not of the room that a decoration makes', () {
      final (:line, :computed) = compute(
        inputOf(
          List.filled(100, 'Việt').join(' '),
          decorations: const [LineDecoration(10, 10, 'before', .before)],
        ),
      );
      expect(line.texts.first, contains('\uFFFC'));
      expect(computed, isNot(contains(0)));
      expect(computed, hasLength(line.texts.length - 1));
      expect(line.width, closeTo(499 * 12 + 40, tolerance));
    });

    test('and leave a last piece alone that has to be measured', () {
      final (:line, :computed) = compute(
        inputOf('${List.filled(100, 'Việt').join(' ')} →'),
      );
      final last = line.texts.length - 1;
      expect(computed, hasLength(last));
      expect(line.isWidthKnown, false);
      expect(line.lefts, hasLength(last));
      // Now it is laid out anyway.
      line.getLeft(501);
      expect(line.isWidthKnown, true);
    });

    test('in the style that they have', () async {
      final text = List.filled(100, 'Việt').join(' ');
      for (final wideToken in const [6, 7]) {
        final family = 'Test style $wideToken';
        await loadTestFontWithWidth(
          family,
          letter: 'ệ',
          width: 700,
          isBold: wideToken == 6,
          isItalic: wideToken == 7,
        );
        final typesetter = typesetterOf(fontOf(20, family: family));
        for (final token in const [1, 6, 7]) {
          final isWide = token == wideToken;
          final (:line, :computed) = compute(
            inputOf(text, tokens: [(text.length, token)]),
            newTypesetter: typesetter,
          );
          expect(computed, hasLength(isWide ? 0 : line.texts.length));
          expect(
            line.width,
            closeTo(text.length * 12 + (isWide ? 200 : 0), tolerance),
          );
        }
      }
    });

    test('of Latin, Greek and Cyrillic', () {
      bool isComputed(int charCode) {
        final letter = String.fromCharCode(charCode);
        final (:line, :computed) = compute(
          inputOf(List.filled(200, 'x$letter').join(' ')),
        );
        return computed.length == line.texts.length;
      }

      for (final (first, last) in const [
        (0xC0, 0xD6),
        (0xD8, 0xF6),
        (0xF8, 0x24F),
        (0x388, 0x3CE),
        (0x400, 0x45F),
        (0x1E00, 0x1EFF),
      ]) {
        expect(isComputed(first), true, reason: '$first');
        expect(isComputed(last), true, reason: '$last');
        expect(isComputed(first - 1), false, reason: '$first');
        expect(isComputed(last + 1), false, reason: '$last');
      }
    });

    test('that are not known already', () {
      final typesetter = typesetterOf(font);
      final input = inputOf(List.filled(100, 'Việt Nam').join(' '));
      final before = typesetter.typeset(input, hasOtherFonts: false)..width;
      addTearDown(before.dispose);
      final line = typesetter.typeset(input, hasOtherFonts: false)
        ..reuseWidths(before)
        ..computeWidths();
      addTearDown(line.dispose);
      expect(line.isWidthKnown, true);
      expect(typesetter.widths.letterCount, 0);
    });

    test('with space between them', () {
      final font = fontOf(20, letterSpacing: 1.5);
      final typesetter = typesetterOf(font);
      final text = textOf(vietnamese);
      final input = inputOf(text, spaceWidth: font.spaceWidth);
      final (:line, :computed) = compute(input, newTypesetter: typesetter);
      expect(computed, hasLength(line.texts.length));
      final measured = typesetter.typeset(input, hasOtherFonts: false);
      addTearDown(measured.dispose);
      expect(line.width, closeTo(10000 * 13.5, tolerance));
      expect(measured.width, closeTo(line.width, tolerance));
    });

    test('and asks the engine once for each letter and style', () {
      final typesetter = typesetterOf(font);
      final text = textOf(vietnamese);
      final letters = text.codeUnits.where((c) => c > 0x7F).toSet();
      final widths = typesetter.widths;
      void typesetAll(int token) => compute(
        inputOf(text, tokens: [(text.length, token)]),
        newTypesetter: typesetter,
      );
      expect(widths.letterCount, 0);
      typesetAll(1);
      expect(widths.letterCount, letters.length);
      // Not for another color
      typesetAll(2);
      expect(widths.letterCount, letters.length);
      typesetAll(6);
      expect(widths.letterCount, 2 * letters.length);
      // A line that is drawn whole does not ask.
      final other = typesetterOf(font);
      compute(inputOf('Việt Nam'), newTypesetter: other);
      compute(inputOf('x' * 1000), newTypesetter: other);
      expect(other.widths.letterCount, 0);
    });
  });

  test('draws the looks of characters and of white space', () async {
    final size = 48 * 30;
    Future<Uint32List> look(int token) =>
        drawLine(typeset(inputOf('H  H', tokens: [(4, token)])), 48);
    final plain = await look(1);
    Set<int> rowsIn(Uint32List colors, int from, int to) => {
      for (var y = 0; y < 30; y++)
        for (var x = from; x < to; x++)
          if (colors[48 * y + x] != 0) y,
    };
    expect(plain, hasLength(size));
    expect(rowsIn(plain, 14, 34), isEmpty);
    for (final token in [5, 6, 7, 8, 9]) {
      expect(await look(token), isNot(plain), reason: '$token');
    }
    // The characters stand on 22, and are about 15 pixels high.
    expect(rowsIn(await look(5), 14, 34), everyElement(greaterThan(22)));
    expect(rowsIn(await look(5), 14, 34), isNotEmpty);
    expect(
      rowsIn(await look(8), 14, 34),
      everyElement(inInclusiveRange(10, 20)),
    );
    expect(rowsIn(await look(8), 14, 34), isNotEmpty);
    final colors = await look(9);
    expect(colors[48 * 15 + 24], 0xFFFF0000);
    // Both lines at once
    final both = await drawLine(
      typeset(
        inputOf(
          'H  H',
          tokens: [(4, 5)],
          decorations: const [LineDecoration(1, 5, 'mtk8', .regular)],
        ),
      ),
      48,
    );
    expect(rowsIn(both, 14, 34), {
      ...rowsIn(await look(5), 14, 34),
      ...rowsIn(await look(8), 14, 34),
    });
  });

  group('with space between the letters', () {
    LineTypesetter spacedBy(double space) {
      final fonts = FontMeasurements(readCharWidths);
      addTearDown(fonts.dispose);
      return LineTypesetter(
        font: fonts.readFontInfo(
          BareFontInfo.fromOptions(
            EditorOptions(
              fontFamily: kTestFontFamily,
              fontSize: 20,
              letterSpacing: space,
            ).validate(),
            pixelRatio: 2,
          ),
        ),
        defaultStyle: const PartStyle(color: _kWhite),
        styleOf: _styleOf,
      );
    }

    LineText typesetSpaced(RenderLineInput input, {double space = 4}) {
      final line = spacedBy(space).typeset(input, hasOtherFonts: true);
      addTearDown(line.dispose);
      return line;
    }

    test('the mouse finds the character in front of it', () {
      final line = typesetSpaced(inputOf('éabc'), space: 10);
      for (var i = 0; i < 4; i++) {
        for (final place in [1, 21]) {
          expect(line.charactersAt(line.getLeft(i + 1) + place), (
            start: i,
            end: i + 1,
          ));
        }
      }
    });

    test('it is behind them, as in a browser', () async {
      final line = typesetSpaced(inputOf('HHH'));
      expect(leftsOf(line, 3), [
        for (final cells in [0, 1, 2, 3]) closeTo(16.0 * cells, 1e-3),
      ]);
      final colors = await drawLine(line, 48);
      final plain = await drawLine(typeset(inputOf('H')), 16);
      for (var x = 0; x < 48; x++) {
        for (var y = 0; y < 30; y++) {
          expect(colors[48 * y + x], plain[16 * y + x % 16]);
        }
      }
    });

    test('characters from right to left have their places', () {
      final line = typesetSpaced(inputOf('\u05D0\u05D1,', containsRtl: true));
      // The comma stands behind both letters; the cursor in front of it is at the
      // left one of its two places.
      expect(leftsOf(line, 3), [
        for (final left in [32, 16, 0, 48]) closeTo(left, 1e-3),
      ]);
      final (:left, :width) = line.getExtents(1, 4).single;
      expect(left, closeTo(line.getLeft(2) - 16, 1e-3));
      expect(left + width, closeTo(line.getLeft(4), 1e-3));
    });

    test('is not behind characters without a width', () async {
      for (final text in ['a b  c', 'a b  \u00E9']) {
        final line = typesetSpaced(
          inputOf(
            text,
            whitespace: .all,
            decorations: const [LineDecoration(1, 7, 'mtk9', .regular)],
          ),
        );
        expect(line.width, closeTo(16 * 6, 1e-3));
        expect(leftsOf(line, 6), [
          for (var i = 0; i <= 6; i++) closeTo(16.0 * i, 1e-3),
        ]);
        final colors = await drawLine(line, 140);
        // The background is as wide as what is drawn.
        final last = [
          for (var i = 0; i < colors.length; i++)
            if (colors[i] >> 24 > 0x80) i % 140,
        ].reduce((a, b) => a > b ? a : b);
        expect(last, 95);
      }
      for (final mark in ['\u200B', '\u00AD', '\u200F', '\u2060']) {
        final line = typesetSpaced(inputOf('x${mark}y', showsControls: false));
        expect(line.width, closeTo(32, 1e-3), reason: mark);
        expect(line.getLeft(3), closeTo(16, 1e-3), reason: mark);
      }
      for (final space in [1.0, -2.0, 4.0]) {
        final turned = typesetSpaced(
          inputOf('\u05D0\u05D1', containsRtl: true),
          space: space,
        );
        expect(turned.width, closeTo(24 + 2 * space, 1e-3));
        expect(turned.getLeft(1), closeTo(24 + 2 * space, 1e-3));
      }
    });

    test('text in front of text from right to left has its places', () {
      final line = typesetSpaced(
        inputOf(
          'a \u05D0',
          tokens: [(1, 1), (2, 2), (3, 1)],
          isMonospace: false,
          containsRtl: true,
          whitespace: .all,
          spaceWidth: 16,
        ),
      );
      for (var column = 1; column <= 3; column++) {
        final (:left, :width) = line.getExtents(column, column + 1).single;
        expect(left, closeTo(16.0 * (column - 1), 1e-3), reason: '$column');
        expect(width, closeTo(16, 1e-3), reason: '$column');
      }
    });

    test('white space in a line from right to left has its places', () {
      final line = typesetSpaced(
        inputOf(
          '\u05D0  \u05D1',
          tokens: [(1, 1), (3, 2), (4, 1)],
          isMonospace: false,
          containsRtl: true,
          whitespace: .all,
          direction: .rtl,
          spaceWidth: 16,
        ),
      );
      final (left: first, width: _) = line.getExtents(1, 2).single;
      expect(line.getLeft(2), closeTo(first, 1e-3));
      expect(line.getLeft(3), closeTo(first - 16, 1e-3));
      final (:left, :width) = line.getExtents(3, 4).single;
      expect(left, closeTo(first - 32, 1e-3));
      expect(width, closeTo(16, 1e-3));
    });

    test('the label of the button behind it has its margin', () async {
      final line = typesetSpaced(inputOf('x' * 30, limit: 20));
      final colors = await drawLine(line, 60, from: 310);
      final label = typesetSpaced(inputOf('Show'));
      final plain = await drawLine(label, 40);
      // The first column of the S, behind 10 pixels, a margin of 4 and a border
      int firstInk(Uint32List colors, int width, int from, int background) => [
        for (var x = from; x < width; x++)
          if ([for (var y = 8; y < 20; y++) colors[width * y + x]]
              .any((color) => color != background))
            x,
      ].first;
      expect(
        firstInk(colors, 60, 12, 0xFF00FF00) - 15,
        firstInk(plain, 40, 0, 0),
      );
    });

    test('a full-width character is in the middle of its cells', () async {
      final line = typesetSpaced(inputOf('H漢H', usesTwoCells: true));
      final colors = await drawLine(line, 72);
      bool hasInk(int x) =>
          [for (var y = 0; y < 30; y++) colors[72 * y + x]].any((c) => c != 0);
      final inked = [
        for (var x = 16; x < 40; x++)
          if (hasInk(x)) x,
      ];
      expect((inked.first - 16) - (39 - inked.last), inInclusiveRange(-5, 1));
    });
  });

  test('draws a button behind a line that is too long', () async {
    final line = typeset(inputOf('x' * 700, limit: 600));
    final label = paragraphOf('Show more (100 chars)');
    final width = label.maxIntrinsicWidth;
    expect(width, closeTo(21 * 12, 21 * _kErrorOfCharacter));

    /// Draws from 7190 to [to] of the line, whose characters stand on 35.
    Future<Uint32List> drawUntil(double to) async {
      final recorder = PictureRecorder();
      line.paint(Canvas(recorder), const Offset(-7190, 35), from: 7190, to: to);
      final picture = recorder.endRecording();
      final image = await picture.toImage(300, 60);
      final data = await image.toByteData();
      image.dispose();
      picture.dispose();
      return data!.buffer.asUint32List();
    }

    bool hasButton(Uint32List colors) => colors[300 * 30 + 10] != 0;
    expect(hasButton(await drawUntil(7200)), isFalse);
    final colors = await drawUntil(7201);
    int at(int x, int y) => colors[300 * y + x];
    const red = 0xFF0000FF, green = 0xFF00FF00;
    // The border is one pixel wide, and four from the text.
    expect(
      [
        for (final x in [9, 10, 11]) at(x, 30),
      ],
      [0, red, green],
    );
    // This edge is where the text ends, which on Linux is a 3000th of a pixel
    // before it: too little to be seen.
    for (final (x, color) in [(270, green), (271, red), (272, 0)]) {
      for (final shift in [0, 8, 16, 24]) {
        expect(at(x, 30) >> shift & 0xFF, closeTo(color >> shift & 0xFF, 5));
      }
    }
    final rows = [
      for (var y = 0; y < 60; y++)
        if (at(140, y) == red) y,
    ];
    // The font is 20 pixels high above and 6 below.
    expect(rows, [10, 45]);
    expect(
      [at(140, 9), at(140, 11), at(140, 44), at(140, 46)],
      [0, green, green, 0],
    );
    // Its corners are round, with a radius of 2 outside and 1 inside.
    final outline = await draw(262, (canvas) {
      const box = Rect.fromLTWH(0, 0, 262, 26);
      canvas
        ..drawRRect(
          .fromRectAndRadius(box, const .circular(2)),
          Paint()..color = _kGreen,
        )
        ..drawDRRect(
          .fromRectAndRadius(box, const .circular(2)),
          .fromRectAndRadius(box.deflate(1), const .circular(1)),
          Paint()..color = _kRed,
        );
    });
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 4; x++) {
        expect(at(x + 10, y + 10), outline[262 * y + x], reason: '$x, $y');
      }
    }
    // The text
    final expected = await draw(260, (canvas) {
      canvas
        ..drawPaint(Paint()..color = _kGreen)
        ..drawParagraph(label, Offset(5, 22 - label.paintedBaseline));
    });
    for (var y = 4; y < 27; y++) {
      for (var x = 3; x < 259; x++) {
        expect(at(x + 10, y + 13), expected[260 * y + x], reason: '$x, $y');
      }
    }

    // It has no place yet as long as the text before it is not measured.
    final measured = typeset(
      inputOf('x' * 2000, limit: 1900),
      hasOtherFonts: true,
    );
    await drawLine(measured, 100);
    expect(measured.laidOut, [0]);
  });

  test('joins places with less than a pixel between them', () {
    final join = LineText.joinExtents;
    expect(join([]), isEmpty);
    expect(join([(left: 11.0, width: 9.0), (left: 1.0, width: 10.0)]), [
      (left: 1.0, width: 19.0),
    ]);
    expect(join([(left: 0.0, width: 10.0), (left: 10.9, width: 1.0)]), [
      (left: 0.0, width: 11.9),
    ]);
    expect(
      join([(left: 0.0, width: 10.0), (left: 11.0, width: 1.0)]),
      hasLength(2),
    );
    expect(join([(left: 2.0, width: 10.0), (left: 3.0, width: 1.0)]), [
      (left: 2.0, width: 10.0),
    ]);
  });

  test('has the places of a long line across its pieces', () {
    final line = typeset(inputOf('x' * 1000), hasOtherFonts: true);
    final (:left, :width) = line.getExtents(1, 901).single;
    expect(left, 0);
    expect(width, closeTo(10800, 900 * _kErrorOfCharacter));
  });

  test('has nothing behind the limit of a line from right to left', () {
    final line = typeset(
      inputOf(
        '\u05D0\u05D1\u05D2\u05D3\u05D4',
        containsRtl: true,
        direction: .rtl,
        limit: 2,
      ),
    );
    expect(line.getExtents(4, 5), [(left: line.getLeft(4), width: 0.0)]);
  });

  test('has the end of a line from right to left on its left side', () {
    final line = typeset(
      inputOf(
        '\u05D0\u05D1cd',
        tokens: [(2, 1), (4, 2)],
        containsRtl: true,
        direction: .rtl,
      ),
    );
    expect(leftsOf(line, 4), [
      for (final left in [48, 36, 0, 12, 24]) closeTo(left, 1e-3),
    ]);
  });

  test('draws what stands behind a form feed', () async {
    for (final text in ['a\u000Bb', 'a\u000Cb']) {
      final input = inputOf(text, showsControls: false);
      for (final hasOtherFonts in [false, true]) {
        final line = typeset(input, hasOtherFonts: hasOtherFonts);
        expect(leftsOf(line, 3), [
          for (final left in [0, 12, 24, 36]) closeTo(left, 1e-3),
        ]);
        final colors = await drawLine(line, 36);
        expect([
          for (var y = 0; y < 30; y++)
            for (var x = 24; x < 36; x++) colors[36 * y + x],
        ], contains(isNot(0)));
      }
    }
  });

  test('puts the characters on a whole pixel of the screen', () {
    // The font reaches 40.8 pixels up and 12 down here, for which Chrome takes 41
    // and 12. The smaller half of what is left is above them.
    for (final (height, below) in [
      (20.0, 41 - 7),
      (25.0, 41 - 2),
      (27.0, 41 + 0),
      (40.0, 41 + 13),
    ]) {
      final baseline = typesetter.baselineIn(height) * 2;
      expect(baseline.floor(), below);
      // So little that nobody sees it, but the errors of the engine are smaller.
      expect(baseline - below, 1 / 256);
    }
  });

  test('small errors do not move the characters by a pixel', () {
    for (final (size, height, ratio, below) in [
      // The font reaches 4.5 pixels down, for which Chrome takes 5.
      (15.0, 23.0, 1.0, 16),
      // A browser at 90%: the line has 17.9999995 pixels.
      (12.0, 20.0, 0.8999999761581421, 13),
    ]) {
      final it = typesetterOf(fontOf(size, pixelRatio: ratio));
      expect(
        it.baselineIn(height) * ratio,
        moreOrLessEquals(below + 1 / 256),
        reason: '$size',
      );
    }
  });

  test('leaves the gap out that a font asks for between lines', () async {
    // As Monaco has it. The engine would put half of it on each side.
    await loadTestFontWithGap('gap', 200);
    double reachOf(String family) {
      final paragraph = (ParagraphBuilder(
        ParagraphStyle(fontFamily: family, fontSize: 20),
      )..addText('x')).build()..layout(const ParagraphConstraints(width: 100));
      final result = paragraph.alphabeticBaseline;
      paragraph.dispose();
      return result;
    }

    expect(reachOf('gap') - reachOf(kTestFontFamily), closeTo(2, 1e-3));
    for (final family in [kTestFontFamily, 'gap']) {
      final it = typesetterOf(fontOf(20, family: family));
      expect(it.baselineIn(24) * 2, 38 + 1 / 256, reason: family);
    }
  });

  late ViewLine line;

  /// Another one with the same look.
  _CountingTypesetter createCounting() => _CountingTypesetter(
    font: font,
    defaultStyle: const PartStyle(color: _kWhite),
    styleOf: _styleOf,
  );

  const conditions = ViewLineConditions(
    lineNumber: 1,
    inlineDecorations: [],
    textDirection: .ltr,
    hasVariableFonts: false,
    tabSize: 4,
    mightContainRtl: false,
  );

  void update(String text, LineTypesetter typesetter, {int limit = -1}) =>
      line.update(
        inputOf(text, limit: limit),
        typesetter,
        conditions: conditions,
        hasOtherFonts: false,
      );

  group('with an atlas of glyphs', () {
    setUp(() => GlyphAtlas.fillsAlone = false);
    tearDown(() => GlyphAtlas.fillsAlone = true);

    /// What [line] looks like on a screen with two pixels for each point.
    Future<Uint32List> drawWith(
      GlyphAtlas? atlas,
      LineText line, {
      double from = 0,
      double to = 400,
      bool isDraft = false,
    }) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(2);
      const place = (offset: Offset.zero, scale: 2.0);
      final picture = TextPicture(place: place, draftPlace: place)
        ..isDraft = isDraft;
      final isUsed = atlas != null && atlas.begin(canvas, picture);
      line.paint(
        canvas,
        Offset(-from, 22),
        from: from,
        to: to,
        atlas: isUsed ? atlas : null,
      );
      if (isUsed) {
        atlas.end();
      }
      final result = recorder.endRecording();
      final image = await result.toImage(2 * (to - from).ceil(), 60);
      final data = await image.toByteData();
      image.dispose();
      result.dispose();
      return data!.buffer.asUint32List();
    }

    /// An atlas that has the characters of [texts].
    Future<GlyphAtlas> atlasWith(List<String> texts) async {
      final atlas = typesetter.acquireAtlas()!;
      addTearDown(atlas.release);
      for (final text in texts) {
        for (final style in [1, 6, 7]) {
          final line = typeset(inputOf(text, tokens: [(text.length, style)]));
          // The first picture of an atlas asks for nothing.
          for (var i = 0; i < 2; i++) {
            await drawWith(atlas, line);
            await atlas.fill();
          }
        }
      }
      expect(atlas.isTrusted, isTrue);
      return atlas;
    }

    void expectSame(Uint32List pixels, Uint32List others, String reason) {
      final (a, b) = (pixels.buffer.asUint8List(), others.buffer.asUint8List());
      var most = 0;
      for (var i = 0; i < a.length; i++) {
        most = math.max(most, (a[i] - b[i]).abs());
      }
      expect(most, lessThanOrEqualTo(1), reason: reason);
      expect(others.any((color) => color != 0), isTrue, reason: reason);
    }

    test('lays out only what is not plain text', () async {
      final atlas = await atlasWith(['ab cd']);
      for (final (name, input, isPlain) in [
        ('plain', inputOf('ab cd'), true),
        ('bold', inputOf('ab cd', tokens: [(5, 6)]), true),
        ('italic', inputOf('ab cd', tokens: [(2, 1), (5, 7)]), true),
        ('underlined', inputOf('ab cd', tokens: [(2, 1), (5, 5)]), false),
        ('struck through', inputOf('ab cd', tokens: [(5, 8)]), false),
        ('with a background', inputOf('ab cd', tokens: [(5, 9)]), false),
        ('full-width', inputOf('ab\u4E2D'), false),
        ('with a mark', inputOf('ab\u0301'), false),
        ('from right to left', inputOf('ab', direction: .rtl), false),
        ('not monospace', inputOf('ab', isMonospace: false), false),
        (
          'white space that is shown',
          inputOf('ab cd', whitespace: .all),
          false,
        ),
        (
          'with room of its own',
          inputOf('ab', decorations: [const .new(3, 3, 'after', .after)]),
          false,
        ),
      ]) {
        final line = typeset(input);
        final pixels = await drawWith(atlas, line);
        expect(line.laidOut, isPlain ? isEmpty : [0], reason: name);
        expectSame(pixels, await drawWith(null, typeset(input)), name);
      }
    });

    test('lets go of the paragraph when it is no longer needed', () async {
      final atlas = await atlasWith(['ab']);
      final line = typeset(inputOf('ab'));
      final expected = await drawWith(null, line);
      await drawWith(null, line);
      expect(
        [line.laidOut, line.recorded],
        [
          [0],
          [0],
        ],
      );

      // A draft takes what is ready, and keeps it.
      expect(await drawWith(atlas, line, isDraft: true), expected);
      expect(
        [line.laidOut, line.recorded],
        [
          [0],
          [0],
        ],
      );
      expectSame(await drawWith(atlas, line), expected, 'no draft');
      expect([line.laidOut, line.recorded], [isEmpty, isEmpty]);
      await drawWith(atlas, line, isDraft: true);
      expect(line.laidOut, isEmpty);
    });

    test('keeps a paragraph that is asked for places', () async {
      final atlas = await atlasWith(['é a']);
      final line = typeset(inputOf('é a'));
      await drawWith(atlas, line);
      expect(line.laidOut, isEmpty);
      expect(line.getLeft(2), isPositive);
      expect(line.laidOut, [0]);
      await drawWith(atlas, line);
      expect(line.laidOut, [0]);
      expect(line.recorded, isEmpty);
    });

    test('keeps what it knows when its width is asked for', () async {
      final text = 'ế ộ ữ đ ' * 80;
      final atlas = await atlasWith(['ế ộ ữ đ ế']);
      final line = typeset(inputOf(text));
      expect(line.width, isPositive);
      await drawWith(atlas, line, to: 4000);
      expect(line.laidOut, isEmpty);
      final before = line.withGrid;
      expect(before.length, greaterThan(1));
      expect(line.width, isPositive);
      expect(line.withGrid, before);
    });

    test('lets go of what it knows of pieces far away', () async {
      final atlas = await atlasWith(['x']);
      final line = typeset(inputOf('x' * 4000));
      for (var from = 0.0; from < 47000; from += 2000) {
        await drawWith(atlas, line, from: from, to: from + 100);
        line.release(from: from, to: from + 100);
      }
      expect(line.withGrid.length, inInclusiveRange(1, 3));
    });

    test('draws only the pieces in view, in their places', () async {
      final atlas = await atlasWith(['x x']);
      final text = '${'x' * 199} ' * 10;
      final line = typeset(inputOf(text));
      for (final (from, to) in [(0.0, 100.0), (4750.0, 4850.0)]) {
        final before = GlyphAtlas.pieceCount;
        final pixels = await drawWith(atlas, line, from: from, to: to);
        expect(GlyphAtlas.pieceCount - before, from == 0 ? 1 : 2);
        expectSame(
          pixels,
          await drawWith(null, typeset(inputOf(text)), from: from, to: to),
          '$from',
        );
      }
    });

    test('draws the button of a line that is too long above it', () async {
      final atlas = await atlasWith(['x']);
      final input = inputOf('x' * 30, limit: 5);
      expectSame(
        await drawWith(atlas, typeset(input)),
        await drawWith(null, typeset(input)),
        'button',
      );
    });

    test('makes paragraphs ahead as long as there is time', () {
      LineText line = typeset(inputOf('x' * 2000));
      bool prepare(double from, double to, {int count = 9}) => line
          .prepareParagraphs(from: from, to: to, mayGoOn: () => count-- > 0);

      for (final (from, to, expected) in [
        (0.0, 100.0, [0]),
        (0.0, 4800.0, [0]),
        (0.0, 4801.0, [0, 1]),
        (4799.0, 5000.0, [0, 1]),
        (4800.0, 5000.0, [1]),
        (23000.0, 23900.0, [4]),
      ]) {
        line = typeset(inputOf('x' * 2000));
        expect(prepare(from, to), isTrue);
        expect([line.laidOut, line.recorded], [expected, expected]);
      }

      line = typeset(inputOf('x' * 2000));
      expect(prepare(0, 24000, count: 0), isFalse);
      expect(line.recorded, isEmpty);
      expect(prepare(0, 24000, count: 2), isFalse);
      expect(line.recorded, [0, 1]);
      // What is there needs no time.
      expect(prepare(0, 24000, count: 3), isTrue);
      expect(line.recorded, [0, 1, 2, 3, 4]);
      expect(prepare(0, 24000, count: 0), isTrue);
    });

    test('has none for a font of which only the engine knows the look', () {
      GlyphAtlas? acquire(FontInfo font) {
        final atlas = typesetterOf(font).acquireAtlas();
        if (atlas != null) {
          addTearDown(atlas.release);
        }
        return atlas;
      }

      FontInfo read(EditorOptions options) {
        final fonts = FontMeasurements(readCharWidths);
        addTearDown(fonts.dispose);
        return fonts.readFontInfo(
          BareFontInfo.fromOptions(options.validate(), pixelRatio: 2),
        );
      }

      expect(acquire(font), isNotNull);
      expect(acquire(font), same(acquire(font)));
      expect(acquire(fontOf(20, letterSpacing: 1)), isNull);
      expect(
        acquire(
          read(
            EditorOptions(
              fontFamily: kTestFontFamily,
              fontSize: 20,
              fontLigatures: .on,
            ),
          ),
        ),
        isNull,
      );
      GlyphAtlas.isEnabled = false;
      addTearDown(() => GlyphAtlas.isEnabled = true);
      expect(acquire(font), isNull);
    });
  });

  group('ViewLine', () {
    setUp(() => line = ViewLine());

    test('one that could not be made waits for nothing', () {
      // Else the text would ask for one picture after another.
      expect(
        line.prepareParagraphs(from: 0, to: 9, mayGoOn: () => false),
        isTrue,
      );
    });
    tearDown(() => line.dispose());

    test('has no width as long as it has no text', () {
      expect(line.width, 0);
      expect(line.isWidthKnown, isTrue);
      expect(line.getExtents(1, 2), isNull);
      expect(line.isInvalid, isTrue);
    });

    test('is made again only when it looks different', () {
      final typesetter = createCounting();
      update('abc', typesetter);
      expect((line.isInvalid, line.width), (false, 36));
      // No limit
      final (:extents, :isOutside) = line.getExtents(2, 4)!;
      expect(extents, [(left: 12.0, width: 24.0)]);
      expect(isOutside, isFalse);
      line.invalidate();
      expect(line.isInvalid, isTrue);
      update('abc', typesetter);
      expect((line.isInvalid, typesetter.count), (false, 1));
      update('abcd', typesetter);
      expect((line.width, typesetter.count), (48, 2));
      final other = createCounting();
      update('abcd', other);
      expect((typesetter.count, other.count), (2, 1));
    });

    test('has the places up to the limit, and one behind it', () {
      update('abcdefghij', createCounting(), limit: 5);
      for (final (start, end, left, width) in const [
        (0, 0, 0.0, 0.0),
        (1, 1, 0.0, 0.0),
        (2, 4, 12.0, 24.0),
        (3, 6, 24.0, 36.0),
        (3, 9, 24.0, 36.0),
        (6, 6, 60.0, 0.0),
        (6, 7, 60.0, 0.0),
        (6, 9, 60.0, 0.0),
      ]) {
        final (:extents, :isOutside) = line.getExtents(start, end)!;
        expect(extents, [(left: left, width: width)], reason: '$start, $end');
        expect(isOutside, isFalse);
      }
      expect(line.width, greaterThan(60));
      for (final (start, end) in const [(7, 7), (7, 9), (20, 30)]) {
        final (:extents, :isOutside) = line.getExtents(start, end)!;
        expect(extents, [(left: line.width, width: 0.0)]);
        expect(isOutside, isTrue);
      }
    });

    test('has a column at each place, up to the limit', () {
      expect(line.getColumnAt(5), isNull);
      update('abcdefghij', createCounting());
      expect(line.getColumnAt(500), 11);
      update('abcdefghij', createCounting(), limit: 5);
      expect(line.getColumnAt(47), 5);
      expect(line.getColumnAt(500), 6);
      update('abc', createCounting(), limit: 5);
      expect(line.getColumnAt(500), 4);
    });
  });
}
