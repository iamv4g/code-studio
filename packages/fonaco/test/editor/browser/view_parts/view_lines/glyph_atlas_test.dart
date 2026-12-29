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
            // Where two letters touch, a pixel is mixed in another order.
            expect(it.most, lessThanOrEqualTo(16), reason: '$place $it');
            expect(it.count, lessThan(it.lit ~/ 500), reason: '$place $it');
            expect(GlyphAtlas.all, isEmpty);
          }
        });
      });
    }
  }
}
