// Upstream has no test file for selection.ts.

import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:test/test.dart';

void main() {
  final forward = Selection(1, 2, 3, 4);
  final backward = Selection(3, 4, 1, 2);

  test('keeps its orientation while the range is ordered', () {
    expect(backward.toString(), '[3,4 -> 1,2]');
    expect(Range.lift(backward).toString(), '[1,2 -> 3,4]');
    expect(backward.getSelectionStart().toString(), '(3,4)');
    expect(backward.getPosition().toString(), '(1,2)');
  });

  test('direction', () {
    expect(forward.getDirection(), SelectionDirection.ltr);
    expect(backward.getDirection(), SelectionDirection.rtl);
    expect(Selection(2, 5, 2, 1).getDirection(), SelectionDirection.rtl);
    expect(Selection(1, 1, 1, 1).getDirection(), SelectionDirection.ltr);
  });

  test('moving an end keeps the direction, also through Range', () {
    final Range range = backward;
    expect(range.setEndPosition(5, 6).toString(), '[5,6 -> 1,2]');
    expect(range.setStartPosition(1, 1).toString(), '[3,4 -> 1,1]');
    expect(forward.setEndPosition(5, 6).toString(), '[1,2 -> 5,6]');
    expect(forward.setStartPosition(1, 1).toString(), '[1,1 -> 3,4]');
  });

  test('created from positions and ranges', () {
    const start = Position(3, 4);
    expect(Selection.fromPositions(start).toString(), '[3,4 -> 3,4]');
    expect(
      Selection.fromPositions(start, const Position(1, 2)).toString(),
      '[3,4 -> 1,2]',
    );
    expect(
      Selection.fromRange(forward, SelectionDirection.rtl).toString(),
      '[3,4 -> 1,2]',
    );
    expect(
      Selection.createWithDirection(
        1,
        2,
        3,
        4,
        SelectionDirection.rtl,
      ).toString(),
      '[3,4 -> 1,2]',
    );
  });

  test('equality looks at the orientation', () {
    expect(forward.equalsRange(backward), isTrue);
    expect(forward.equalsSelection(backward), isFalse);
    expect(
      Selection.selectionsArrEqual([forward], [Selection(1, 2, 3, 4)]),
      isTrue,
    );
    expect(Selection.selectionsArrEqual([forward], [backward]), isFalse);
    expect(Selection.selectionsArrEqual([forward], []), isFalse);
    expect(Selection.selectionsArrEqual(null, null), isTrue);
    expect(Selection.selectionsArrEqual(null, []), isFalse);
    expect(Selection.selectionsArrEqual([], null), isFalse);
  });

  test('toJson has the fields of the range as well', () {
    expect(backward.toJson(), {
      'startLineNumber': 1,
      'startColumn': 2,
      'endLineNumber': 3,
      'endColumn': 4,
      'selectionStartLineNumber': 3,
      'selectionStartColumn': 4,
      'positionLineNumber': 1,
      'positionColumn': 2,
    });
  });
}
