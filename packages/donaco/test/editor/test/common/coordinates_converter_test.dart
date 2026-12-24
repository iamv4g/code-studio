import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:test/test.dart';

import 'test_text_model.dart';

void main() {
  test('the view that shows each line as it is', () {
    final model = createTextModel('one\ntwo');
    addTearDown(model.dispose);
    final converter = IdentityCoordinatesConverter(model);

    // Positions outside of the text become valid.
    const outside = Position(9, 9);
    const end = Position(2, 4);
    expect(converter.convertViewPositionToModelPosition(outside), end);
    expect(converter.convertModelPositionToViewPosition(outside), end);
    expect(converter.validateViewPosition(const .new(1, 1), outside), end);

    const outsideRange = Range(1, 2, 9, 9);
    const validRange = Range(1, 2, 2, 4);
    expect(converter.convertViewRangeToModelRange(outsideRange), validRange);
    expect(converter.convertModelRangeToViewRange(outsideRange), validRange);
    expect(
      converter.validateViewRange(const .new(1, 1, 1, 1), outsideRange),
      validRange,
    );

    // Every line of the text is there, and only those.
    for (final (line, isVisible) in [
      (0, false),
      (1, true),
      (2, true),
      (3, false),
    ]) {
      expect(converter.modelPositionIsVisible(.new(line, 1)), isVisible);
      expect(
        converter.modelRangeIsVisible(.new(line, 1, 2, 1)),
        isVisible && line <= 2,
      );
      expect(converter.modelRangeIsVisible(.new(1, 1, line, 1)), isVisible);
    }
    expect(converter.getModelLineViewLineCount(2), 1);
    expect(converter.getViewLineNumberOfModelPosition(2, 3), 2);
  });
}
