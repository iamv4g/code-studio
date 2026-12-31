@TestOn('vm')
library;

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view/view_part.dart';

void main() {
  test('snapToPixels goes down from the middle of a pixel', () {
    for (final (ratio, top, row) in [
      (1.5, 19.0, 29),
      // Above the editor too
      (1.5, -19.0, -28),
      // 13.4999996, as a browser at 90% has it
      (0.8999999761581421, 15.0, 14),
      (1.5, 18.9, 28),
    ]) {
      final box = snapToPixels(
        Rect.fromLTRB(top, top, top + 40, top + 40),
        ratio,
      );
      expect(box.top * ratio, moreOrLessEquals(row.toDouble()), reason: '$top');
      expect(box.left, box.top);
    }
  });
}
