import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/glyph_atlas.dart';

import '../../../../support/atlas_pixels.dart';
import '../../../../support/test_font.dart';

void main() {
  setUpAll(loadTestFont);
  tearDown(() => GlyphAtlas.isEnabled = false);

  for (final ratio in [1.0, 1.25, 1.5, 1.75, 2.0, 3.0]) {
    for (final size in [9.0, 12.0, 13.0, 14.0, 17.0, 20.0]) {
      testWidgets('size $size with $ratio pixels for each point', (
        tester,
      ) async {
        await tester.runAsync(() async {
          for (final (scroll, place, isLight) in [
            (Offset.zero, Offset.zero, false),
            (const Offset(7, 5), Offset.zero, true),
            (const Offset(0, 3), const Offset(0.3, 0.7), false),
          ]) {
            final it = await compareAtlasPixels(
              fontFamily: kTestFontFamily,
              fontSize: size,
              ratio: ratio,
              scroll: scroll,
              place: place,
              isLight: isLight,
            );
            expect(it.isTrusted, isTrue);
            expect((it.pieces, it.paragraphs), (5, 0));
            // A pixel is rounded once more where two letters touch.
            expect(it.most, lessThanOrEqualTo(1), reason: '$place $it');
            expect(GlyphAtlas.all, isEmpty);
          }
        });
      });
    }
  }

  testWidgets('a letter of two glyphs stays a paragraph', (tester) async {
    await tester.runAsync(() async {
      for (final y in [0.0, 0.2, 0.4, 0.6, 0.8]) {
        final it = await compareAtlasPixels(
          fontFamily: kTestFontFamily,
          text: 'plain\n\u01CD \u022E\nplain',
          place: Offset(0, y),
        );
        expect((it.isTrusted, it.pieces, it.paragraphs), (true, 2, 1));
        expect(it.most, lessThanOrEqualTo(1), reason: '$y $it');
      }
    });
  });

  testWidgets('lines so low that their letters overlap', (tester) async {
    await tester.runAsync(() async {
      for (final height in [9.0, 12.0, 15.0]) {
        for (final ratio in [1.0, 1.25, 2.0]) {
          final it = await compareAtlasPixels(
            fontFamily: kTestFontFamily,
            lineHeight: height,
            ratio: ratio,
          );
          expect((it.isTrusted, it.pieces, it.paragraphs), (true, 5, 0));
          expect(it.most, lessThanOrEqualTo(1), reason: '$height $ratio $it');
        }
      }
    });
  });
}
