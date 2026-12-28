import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:test/test.dart';

void main() {
  test('IndentGuide has one kind of column, not in upstream', () {
    IndentGuide guide({int? visibleColumn, int? column}) => IndentGuide(
      visibleColumn: visibleColumn,
      column: column,
      level: 0,
      isActive: false,
      horizontalLine: null,
      forWrappedLinesAfterColumn: null,
      forWrappedLinesBeforeOrAtColumn: null,
    );
    expect(guide(visibleColumn: 1).column, isNull);
    expect(guide(column: 1).visibleColumn, isNull);
    expect(guide, throwsArgumentError);
    expect(() => guide(visibleColumn: 1, column: 1), throwsArgumentError);
  });
}
