@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'test_font.dart';

double _widthOf(String text, {bool ligatures = true}) {
  final builder = ParagraphBuilder(ParagraphStyle(fontFamily: kTestFontFamily))
    ..pushStyle(
      TextStyle(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        fontFeatures: [if (!ligatures) const FontFeature.disable('calt')],
      ),
    )
    ..addText(text);
  final paragraph = builder.build()
    ..layout(const ParagraphConstraints(width: double.infinity));
  final width = paragraph.maxIntrinsicWidth;
  paragraph.dispose();
  return width;
}

void main() {
  setUpAll(loadTestFont);

  test('the font is the one of the release', () {
    final readme = File('test/fonts/README.md').readAsStringSync();
    final expected = RegExp('SHA-256: `([0-9a-f]{64})`').firstMatch(readme)![1];
    final result = Process.runSync('shasum', ['-a', '256', testFontFile.path]);
    expect((result.stdout as String).split(' ').first, expected);
  });

  test('all characters of the font are of one width', () {
    for (final text in ['i', 'W', ' ', 'ệ', 'Ữ', 'đ', 'e\u0302\u0323']) {
      expect(_widthOf(text), closeTo(12, 0.01), reason: text);
    }
    expect(_widthOf('i' * 100), closeTo(1200, 0.01));
  });

  test('a ligature is as wide as its characters', () {
    for (final text in ['=>', '!==', '->', 'www']) {
      expect(_widthOf(text), closeTo(12.0 * text.length, 0.01), reason: text);
      expect(
        _widthOf(text, ligatures: false),
        closeTo(12.0 * text.length, 0.01),
        reason: text,
      );
    }
  });
}
