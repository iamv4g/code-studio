@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/config/char_width_reader.dart';
import 'package:fonaco/src/editor/browser/config/font_style.dart';

import '../../../support/test_font.dart';

BareFontInfo _font({
  String family = kTestFontFamily,
  String weight = 'normal',
  double size = 20,
  EditorFontLigatures ligatures = .off,
  EditorFontVariations variations = .off,
  double letterSpacing = 0,
}) => BareFontInfo.fromOptions(
  EditorOptions(
    fontFamily: family,
    fontWeight: weight,
    fontSize: size,
    fontLigatures: ligatures,
    fontVariations: variations,
    letterSpacing: letterSpacing,
  ).validate(),
  pixelRatio: 2,
);

void main() {
  setUpAll(loadTestFont);

  double widthOf(
    String text, {
    BareFontInfo? font,
    CharWidthRequestType type = .regular,
  }) => readCharWidths(font ?? _font(), [CharWidthRequest(text, type)]).single;

  test('the width of a text, not rounded', () {
    expect(readCharWidths(_font(), const []), isEmpty);
    expect(
      readCharWidths(_font(size: 13), const [
        CharWidthRequest('n'),
        CharWidthRequest(' '),
        CharWidthRequest('==='),
      ]),
      [closeTo(7.8, 1e-4), closeTo(7.8, 1e-4), closeTo(23.4, 1e-4)],
    );
    expect(widthOf('ab', font: _font(letterSpacing: 1.5)), closeTo(27, 1e-4));
    expect(widthOf('a ', type: .bold), closeTo(24, 1e-4));
    expect(widthOf('a ', type: .italic), closeTo(24, 1e-4));
  });

  test(
    'the width of the font where the engine scales it by a rounded factor',
    () {
      for (final (measured, width) in [
        (9.00006, 9.0),
        (11.999984741210938, 12.0),
        (7.200047, 7.2),
        (0.0, 0.0),
        (8.4281, 8.428),
        // Not close to a thousandth
        (0.0002, 0.0002),
        (8.4283, 8.4283),
        (8.4287, 8.4287),
        (8.4289, 8.429),
      ]) {
        expect(withoutScaleError(measured), width);
      }
      final [wider, lessWide] = [
        for (final (:size, :width) in kInexactSizes)
          () {
            final font = _font(size: size);
            final builder = ParagraphBuilder(ParagraphStyle())
              ..pushStyle(font.toTextStyle())
              ..addText('n');
            final paragraph = builder.build()
              ..layout(const ParagraphConstraints(width: .infinity));
            final measured = paragraph.maxIntrinsicWidth;
            paragraph.dispose();
            expect(widthOf('n', font: font), width);
            return measured - width;
          }(),
      ];
      expect(wider, inExclusiveRange(0, 1e-4));
      expect(lessWide, inExclusiveRange(-1e-4, 0));
    },
  );

  test('the font of the tests is monospace, also with its ligatures', () {
    final fonts = FontMeasurements(readCharWidths);
    addTearDown(fonts.dispose);
    for (final ligatures in [EditorFontLigatures.off, EditorFontLigatures.on]) {
      final font = fonts.readFontInfo(_font(ligatures: ligatures));
      expect(font.isMonospace, true);
      expect(font.isTrusted, true);
      for (final width in [
        font.typicalHalfwidthCharacterWidth,
        font.spaceWidth,
        font.middotWidth,
        font.maxDigitWidth,
      ]) {
        expect(width, closeTo(12, 1e-4));
      }
    }
  });

  test('the style has what the settings say', () {
    expect(
      _font(
        family: 'A, "B C"',
        weight: '350',
        ligatures: const EditorFontLigatures(
          "'ss01', \"calt\" OFF, 'cv02' 3 , 'liga' on,'cv03'+2",
        ),
        variations: const EditorFontVariations(
          "'wght' 3.5e2, 'wdth' 8.75E1, 'slnt' -10,'opsz'.5",
        ),
        letterSpacing: 0.5,
      ).toTextStyle(color: const Color(0xff112233)),
      TextStyle(
        color: const Color(0xff112233),
        fontFamily: 'A',
        fontFamilyFallback: const ['B C', 'Droid Sans Mono', 'monospace'],
        fontSize: 20,
        fontWeight: const FontWeight(350),
        fontStyle: .normal,
        letterSpacing: 0.5,
        fontFeatures: const [
          FontFeature('ss01'),
          FontFeature('calt', 0),
          FontFeature('cv02', 3),
          FontFeature('liga'),
          FontFeature('cv03', 2),
        ],
        fontVariations: const [
          FontVariation('wght', 350),
          FontVariation('wdth', 87.5),
          FontVariation('slnt', -10),
          FontVariation('opsz', 0.5),
        ],
      ),
    );
    for (final (weight, isBold, expected) in <(String, bool, FontWeight)>[
      ('normal', false, .w400),
      ('normal', true, .w700),
      ('bold', false, .w700),
      ('900', false, .w900),
      ('900', true, .w700),
    ]) {
      expect(
        _font(weight: weight).toTextStyle(isBold: isBold, isItalic: true),
        TextStyle(
          fontFamily: kTestFontFamily,
          fontFamilyFallback: const ['Droid Sans Mono', 'monospace'],
          fontSize: 20,
          fontWeight: expected,
          fontStyle: .italic,
          letterSpacing: 0,
          fontFeatures: const [FontFeature('liga', 0), FontFeature('calt', 0)],
          fontVariations: const [],
        ),
      );
    }
  });

  test('the style has digits of one width if that is asked for', () {
    final style = _font().toTextStyle(hasTabularDigits: true);
    expect(style, isNot(_font().toTextStyle()));
    expect('$style', contains('tnum'));
  });

  test('the style has no space between letters if that is asked for', () {
    expect(
      _font(letterSpacing: 4).toTextStyle(hasLetterSpacing: false),
      _font().toTextStyle(),
    );
  });

  test('measures a text in the style that is asked for', () {
    final font = _font();
    expect(const CharWidthRequest('m').styleIn(font), font.toTextStyle());
    expect(
      const CharWidthRequest('m', .bold).styleIn(font),
      font.toTextStyle(isBold: true),
    );
    expect(
      const CharWidthRequest('m', .italic).styleIn(font),
      font.toTextStyle(isItalic: true),
    );
  });

  test('a list with something wrong in it counts as empty, as in CSS', () {
    for (final settings in [
      "'liga', 'toolong'",
      "'liga', 'cv03' x",
      "'liga' -1",
      "'liga' 1.5",
      "'liga',",
      "'liga' 'calt'",
      ", 'liga'",
      "'liga\"",
      'liga',
      'normal',
      '',
    ]) {
      expect(
        _font(ligatures: EditorFontLigatures(settings)).toTextStyle(),
        _font(ligatures: const EditorFontLigatures('normal')).toTextStyle(),
        reason: settings,
      );
    }
    for (final settings in ["'wght'", "'wght' on", "'wght' 1.", "'wght' 1e"]) {
      expect(
        _font(variations: EditorFontVariations(settings)).toTextStyle(),
        _font().toTextStyle(),
        reason: settings,
      );
    }
  });
}
