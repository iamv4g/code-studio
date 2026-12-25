// Upstream has no test file for editOperation.ts.

import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:test/test.dart';

void main() {
  const range = Range(1, 2, 3, 4);

  test('insert is an empty range that moves markers', () {
    final operation = SingleEditOperation.insert(const Position(2, 3), 'text');
    expect(operation.range.toString(), '[2,3 -> 2,3]');
    expect(operation.text, 'text');
    expect(operation.forceMoveMarkers, isTrue);
  });

  test('delete has no text', () {
    final operation = const SingleEditOperation.delete(range);
    expect(operation.range, same(range));
    expect(operation.text, isNull);
    expect(operation.forceMoveMarkers, isNull);
    expect(operation.isAutoWhitespaceEdit, isFalse);
    expect(operation.isTracked, isFalse);
  });

  test('asTracked changes nothing else', () {
    const identifier = SingleEditOperationIdentifier(1, 2);
    final operation = const SingleEditOperation(
      range: range,
      text: 'text',
      forceMoveMarkers: true,
      identifier: identifier,
      isAutoWhitespaceEdit: true,
    ).asTracked();
    expect(operation.isTracked, isTrue);
    expect(operation.range, same(range));
    expect(operation.text, 'text');
    expect(operation.forceMoveMarkers, isTrue);
    expect(operation.identifier, same(identifier));
    expect(operation.isAutoWhitespaceEdit, isTrue);
  });

  test('only replaceMove moves markers', () {
    final replace = const SingleEditOperation.replace(range, 'text');
    expect(replace.range, same(range));
    expect(replace.text, 'text');
    expect(replace.forceMoveMarkers, isNull);

    final replaceMove = const SingleEditOperation.replaceMove(range, null);
    expect(replaceMove.range, same(range));
    expect(replaceMove.text, isNull);
    expect(replaceMove.forceMoveMarkers, isTrue);
  });
}
