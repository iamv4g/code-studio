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
          "'ss01', \"calt\" off, 'cv02' 3 , 'liga' on, 'toolong', 'cv03' x",
        ),
        variations: const EditorFontVariations(
          "'wght' 350, 'wdth' 87.5, 'slnt' -10, 'none'",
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
          FontFeature('cv03'),
        ],
        fontVariations: const [
          FontVariation('wght', 350),
          FontVariation('wdth', 87.5),
          FontVariation('slnt', -10),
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
}
