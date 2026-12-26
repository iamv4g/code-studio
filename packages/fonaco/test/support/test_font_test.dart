@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'test_font.dart';

Paragraph _layout(String text, {bool ligatures = true}) {
  final builder = ParagraphBuilder(ParagraphStyle(fontFamily: kTestFontFamily))
    ..pushStyle(
      TextStyle(
        fontFamily: kTestFontFamily,
        fontSize: 20,
        fontFeatures: [if (!ligatures) const FontFeature.disable('calt')],
      ),
    )
    ..addText(text);
  return builder.build()
    ..layout(const ParagraphConstraints(width: double.infinity));
}

double _widthOf(String text, {bool ligatures = true}) {
  final paragraph = _layout(text, ligatures: ligatures);
  final width = paragraph.maxIntrinsicWidth;
  paragraph.dispose();
  return width;
}

Future<Uint8List> _pictureOf(String text, {required bool ligatures}) async {
  final paragraph = _layout(text, ligatures: ligatures);
  final recorder = PictureRecorder();
  Canvas(recorder).drawParagraph(paragraph, Offset.zero);
  final picture = recorder.endRecording();
  final image = await picture.toImage(60, 30);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  paragraph.dispose();
  return data!.buffer.asUint8List();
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
    for (final text in ['=>', '!==', '->', '==']) {
      expect(_widthOf(text), closeTo(12.0 * text.length, 0.01), reason: text);
      expect(
        _widthOf(text, ligatures: false),
        closeTo(12.0 * text.length, 0.01),
        reason: text,
      );
    }
  });

  test('the font draws ligatures', () async {
    for (final text in ['=>', '!==', '->', '==']) {
      expect(
        await _pictureOf(text, ligatures: true),
        isNot(await _pictureOf(text, ligatures: false)),
        reason: text,
      );
    }
    expect(
      await _pictureOf('abc', ligatures: true),
      await _pictureOf('abc', ligatures: false),
    );
  });
}
