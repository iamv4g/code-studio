// Upstream has no test file for rect.ts.

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/editor/common/core/2d/point.dart';
import 'package:donaco/src/editor/common/core/2d/rect.dart';
import 'package:donaco/src/editor/common/core/2d/size.dart';
import 'package:test/test.dart';

Matcher throwsBug(String message) => throwsA(
  isA<BugIndicatingError>().having((e) => e.message, 'message', message),
);

void main() {
  test('rejects reversed sides', () {
    expect(
      () => Rect(3, 0, 1.5, 0),
      throwsBug('Invalid arguments: Horizontally offset by 1.5'),
    );
    expect(
      () => Rect(0, 3, 0, 1),
      throwsBug('Invalid arguments: Vertically offset by 2'),
    );
    expect(
      () => Rect.hull([]),
      throwsBug('Invalid arguments: Horizontally offset by 18014398509481982'),
    );
    expect(() => PixelRange(2, 0.5), throwsBug('Invalid range: [2, 0.5)'));
  });

  test('is a value', () {
    final rect = Rect(1, 2, 3, 4);
    expect(rect, Rect.fromLeftTopWidthHeight(1, 2, 2, 2));
    expect(rect.hashCode, Rect(1, 2, 3, 4).hashCode);
    for (final other in [
      Rect(0, 2, 3, 4),
      Rect(1, 0, 3, 4),
      Rect(1, 2, 9, 4),
      Rect(1, 2, 3, 9),
    ]) {
      expect(rect, isNot(other));
    }
    expect(PixelRange(1, 2), rect.withWidth(1).horizontalRange);
    expect(PixelRange(1, 2).hashCode, PixelRange(1, 2).hashCode);
    expect(PixelRange(1, 2), isNot(PixelRange(1, 3)));
    expect(PixelRange(1, 2), isNot(PixelRange(0, 2)));
  });

  test('withMargin takes its sides as CSS does', () {
    final rect = Rect(10, 10, 20, 20);
    expect(rect.withMargin(1), Rect(9, 9, 21, 21));
    expect(rect.withMargin(1, 2), Rect(8, 9, 22, 21));
    expect(rect.withMargin(1, 2, 3, 4), Rect(6, 9, 22, 23));
    expect(rect.withMargin(0, 1, 1, 0), Rect(10, 10, 21, 21));
  });

  test('fractions stay', () {
    final rect = Rect(0.5, 1.25, 3, 4);
    expect(rect.size, const Size2D(2.5, 2.75));
    expect(rect.leftTop, const Point(0.5, 1.25));
    expect(rect.horizontalRange.length, 2.5);
    expect(rect.toString(), 'Rect{(0.5,1.25), (3,4)}');
    expect(rect.toStyles(), {
      'position': 'absolute',
      'left': '0.5px',
      'top': '1.25px',
      'width': '2.5px',
      'height': '2.75px',
    });
  });

  test('moveToBeContainedIn does not move a rectangle that just fits', () {
    // 0.5 - (0.5 - 0.1) is not 0.1, so computing the side again would move it.
    final rect = Rect(0.1, 0.1, 0.5, 0.5);
    expect(rect.moveToBeContainedIn(rect).leftTop, const Point(0.1, 0.1));
  });
}
