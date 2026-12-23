import 'package:meta/meta.dart';

import 'position.dart';
import 'range.dart';

/// The direction of a selection.
enum SelectionDirection {
  /// The selection starts above where it ends.
  ltr,

  /// The selection starts below where it ends.
  rtl,
}

/// A selection in the editor.
/// The selection is a range that has an orientation.
///
/// It also takes the place of upstream's `ISelection`.
@immutable
class const Selection(
  super.selectionStartLineNumber,
  super.selectionStartColumn,
  super.positionLineNumber,
  super.positionColumn,
) extends Range {
  /// The line number on which the selection has started.
  final int selectionStartLineNumber = selectionStartLineNumber;

  /// The column on [selectionStartLineNumber] where the selection has started.
  final int selectionStartColumn = selectionStartColumn;

  /// The line number on which the selection has ended.
  final int positionLineNumber = positionLineNumber;

  /// The column on [positionLineNumber] where the selection has ended.
  final int positionColumn = positionColumn;

  /// Creates a selection from one or two positions.
  new fromPositions(Position start, [Position? end])
    : this(
        start.lineNumber,
        start.column,
        (end ?? start).lineNumber,
        (end ?? start).column,
      );

  /// Creates a selection from a range, given a direction.
  new fromRange(Range range, SelectionDirection direction)
    : this.withDirection(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
        direction,
      );

  /// Creates a selection from the ends of its range and a direction.
  const new withDirection(
    int startLineNumber,
    int startColumn,
    int endLineNumber,
    int endColumn,
    SelectionDirection direction,
  ) : this(
        direction == .ltr ? startLineNumber : endLineNumber,
        direction == .ltr ? startColumn : endColumn,
        direction == .ltr ? endLineNumber : startLineNumber,
        direction == .ltr ? endColumn : startColumn,
      );

  /// Transform to a human-readable representation.
  @override
  String toString() =>
      '[$selectionStartLineNumber,$selectionStartColumn -> '
      '$positionLineNumber,$positionColumn]';

  /// Test if equals other selection, including the direction.
  @override
  bool operator ==(Object other) =>
      other is Selection &&
      selectionStartLineNumber == other.selectionStartLineNumber &&
      selectionStartColumn == other.selectionStartColumn &&
      positionLineNumber == other.positionLineNumber &&
      positionColumn == other.positionColumn;

  @override
  int get hashCode => Object.hash(
    selectionStartLineNumber,
    selectionStartColumn,
    positionLineNumber,
    positionColumn,
  );

  /// The direction (LTR or RTL).
  SelectionDirection get direction =>
      selectionStartLineNumber == startLineNumber &&
          selectionStartColumn == startColumn
      ? .ltr
      : .rtl;

  /// Create a new selection with a different [positionLineNumber] and
  /// [positionColumn].
  @override
  Selection setEndPosition(int endLineNumber, int endColumn) => .withDirection(
    startLineNumber,
    startColumn,
    endLineNumber,
    endColumn,
    direction,
  );

  /// The position at [positionLineNumber] and [positionColumn].
  Position get position => Position(positionLineNumber, positionColumn);

  /// The position at the start of the selection.
  Position get selectionStart =>
      Position(selectionStartLineNumber, selectionStartColumn);

  /// Create a new selection with a different [selectionStartLineNumber] and
  /// [selectionStartColumn].
  @override
  Selection setStartPosition(int startLineNumber, int startColumn) =>
      .withDirection(
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
        direction,
      );

  /// Test if two lists have equal selections in the same order.
  static bool selectionsArrEqual(List<Selection>? a, List<Selection>? b) {
    if (a == null || b == null) {
      return a == null && b == null;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'selectionStartLineNumber': selectionStartLineNumber,
    'selectionStartColumn': selectionStartColumn,
    'positionLineNumber': positionLineNumber,
    'positionColumn': positionColumn,
  };
}
