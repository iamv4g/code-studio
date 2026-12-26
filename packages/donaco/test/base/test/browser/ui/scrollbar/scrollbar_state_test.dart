// Upstream: src/vs/base/test/browser/ui/scrollbar/scrollbarState.test.ts
import 'package:donaco/src/base/browser/ui/scrollbar/scrollbar_state.dart';
import 'package:test/test.dart';

void main() {
  group('ScrollbarState', () {
    test('inflates slider size', () {
      ScrollbarState stateAt(int scrollPosition) => ScrollbarState(
        arrowSize: 0,
        oppositeScrollbarSize: 0,
        visibleSize: 339,
        scrollSize: 42423,
        scrollPosition: scrollPosition,
      );

      final actual = stateAt(32787);
      expect(actual.arrowSize, 0);
      expect(actual.scrollPosition, 32787);
      expect(actual.size, 339);
      expect(actual.isNeeded, isTrue);
      expect(actual.sliderSize, 20);
      expect(actual.sliderPosition, 249);

      expect(actual.scrollPositionFromOffset(259), 32849);

      // 259 is greater than 230 so page down, 32787 + 339 =  33126
      expect(actual.scrollPositionFromOffsetPaged(259), 33126);

      final moved = stateAt(32849);
      expect(moved.arrowSize, 0);
      expect(moved.scrollPosition, 32849);
      expect(moved.size, 339);
      expect(moved.isNeeded, isTrue);
      expect(moved.sliderSize, 20);
      expect(moved.sliderPosition, 249);
    });

    test('inflates slider size with arrows', () {
      ScrollbarState stateAt(int scrollPosition) => ScrollbarState(
        arrowSize: 12,
        oppositeScrollbarSize: 0,
        visibleSize: 339,
        scrollSize: 42423,
        scrollPosition: scrollPosition,
      );

      final actual = stateAt(32787);
      expect(actual.arrowSize, 12);
      expect(actual.scrollPosition, 32787);
      expect(actual.size, 339);
      expect(actual.isNeeded, isTrue);
      expect(actual.sliderSize, 20);
      expect(actual.sliderPosition, 230);

      expect(actual.scrollPositionFromOffset(240 + 12), 32811);

      // 240 + 12 = 252; greater than 230 so page down, 32787 + 339 =  33126
      expect(actual.scrollPositionFromOffsetPaged(240 + 12), 33126);

      final moved = stateAt(32811);
      expect(moved.arrowSize, 12);
      expect(moved.scrollPosition, 32811);
      expect(moved.size, 339);
      expect(moved.isNeeded, isTrue);
      expect(moved.sliderSize, 20);
      expect(moved.sliderPosition, 230);
    });
  });
}
