import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:test/test.dart';

import '../../../test/browser/config/test_configuration.dart';

/// The scenario `viewLines` compares both functions with upstream. Here are the
/// cases where the port differs, and what a caller has to know.
void main() {
  ViewRevealEvent reveal(Range range) => ViewRevealRangeRequestEvent(
    range,
    source: 'api',
    isMinimal: false,
    verticalType: .simple,
    revealsHorizontally: true,
    scrollType: .immediate,
  );

  ComputedEditorOptions options() {
    final configuration = TestConfiguration(EditorOptions(lineHeight: 20));
    addTearDown(configuration.dispose);
    return configuration.options;
  }

  double? scrollTop(Viewport viewport, Range range) => computeScrollTopToReveal(
    reveal(range),
    viewport,
    options(),
    topOfLine: (lineNumber) => (lineNumber - 1) * 20,
  );

  test(
    'a line whose surrounding begins one pixel above the text is revealed',
    () {
      const viewport = (top: 5, left: 0, width: 400, height: 82);
      // Upstream takes this number for "do nothing".
      expect(scrollTop(viewport, const Range(3, 1, 3, 1)), -1);
    },
  );

  test('a line in the middle of the view needs no scrolling', () {
    const viewport = (top: 100, left: 0, width: 400, height: 400);
    expect(scrollTop(viewport, const Range(14, 1, 14, 1)), 100);
  });

  test('without the places of the characters it scrolls nowhere', () {
    const viewport = (top: 0, left: 0, width: 400, height: 400);
    expect(
      computeScrollLeftToReveal(
        reveal(const Range(1, 1, 2, 1)),
        const [],
        viewport,
        options(),
      ),
      isNull,
    );
  });
}
