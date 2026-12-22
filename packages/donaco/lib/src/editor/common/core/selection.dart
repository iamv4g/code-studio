import 'position.dart';
import 'range.dart';

/// A selection in the editor.
/// The selection is a range that has an orientation.
abstract interface class ISelection {
  /// The line number on which the selection has started.
  int get selectionStartLineNumber;

  /// The column on `selectionStartLineNumber` where the selection has started.
  int get selectionStartColumn;

  /// The line number on which the selection has ended.
  int get positionLineNumber;

  /// The column on `positionLineNumber` where the selection has ended.
  int get positionColumn;
}

/// The direction of a selection.
enum SelectionDirection {
  /// The selection starts above where it ends.
  ltr,

  /// The selection starts below where it ends.
  rtl,
}

/// A selection in the editor.
/// The selection is a range that has an orientation.
class Selection extends Range implements ISelection {
  Selection(
    this.selectionStartLineNumber,
    this.selectionStartColumn,
    this.positionLineNumber,
    this.positionColumn,
  ) : super(
        selectionStartLineNumber,
        selectionStartColumn,
        positionLineNumber,
        positionColumn,
      );

  @override
  final int selectionStartLineNumber;

  @override
  final int selectionStartColumn;

  @override
  final int positionLineNumber;

  @override
  final int positionColumn;

  /// Transform to a human-readable representation.
  @override
  String toString() =>
      '[$selectionStartLineNumber,$selectionStartColumn -> '
      '$positionLineNumber,$positionColumn]';

  /// Test if equals other selection.
  bool equalsSelection(ISelection other) => selectionsEqual(this, other);

  /// Test if the two selections are equal.
  static bool selectionsEqual(ISelection a, ISelection b) =>
      a.selectionStartLineNumber == b.selectionStartLineNumber &&
      a.selectionStartColumn == b.selectionStartColumn &&
      a.positionLineNumber == b.positionLineNumber &&
      a.positionColumn == b.positionColumn;

  /// Get directions (LTR or RTL).
  SelectionDirection getDirection() {
    if (selectionStartLineNumber == startLineNumber &&
        selectionStartColumn == startColumn) {
      return SelectionDirection.ltr;
    }
    return SelectionDirection.rtl;
  }

  /// Create a new selection with a different `positionLineNumber` and
  /// `positionColumn`.
  @override
  Selection setEndPosition(int endLineNumber, int endColumn) {
    if (getDirection() == SelectionDirection.ltr) {
      return Selection(startLineNumber, startColumn, endLineNumber, endColumn);
    }
    return Selection(endLineNumber, endColumn, startLineNumber, startColumn);
  }

  /// Get the position at `positionLineNumber` and `positionColumn`.
  Position getPosition() => Position(positionLineNumber, positionColumn);

  /// Get the position at the start of the selection.
  Position getSelectionStart() =>
      Position(selectionStartLineNumber, selectionStartColumn);

  /// Create a new selection with a different `selectionStartLineNumber` and
  /// `selectionStartColumn`.
  @override
  Selection setStartPosition(int startLineNumber, int startColumn) {
    if (getDirection() == SelectionDirection.ltr) {
      return Selection(startLineNumber, startColumn, endLineNumber, endColumn);
    }
    return Selection(endLineNumber, endColumn, startLineNumber, startColumn);
  }

  // ----

  /// Create a `Selection` from one or two positions
  static Selection fromPositions(IPosition start, [IPosition? end]) {
    end ??= start;
    return Selection(
      start.lineNumber,
      start.column,
      end.lineNumber,
      end.column,
    );
  }

  /// Creates a `Selection` from a range, given a direction.
  static Selection fromRange(Range range, SelectionDirection direction) {
    if (direction == SelectionDirection.ltr) {
      return Selection(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      );
    } else {
      return Selection(
        range.endLineNumber,
        range.endColumn,
        range.startLineNumber,
        range.startColumn,
      );
    }
  }

  /// Create a `Selection` from an `ISelection`.
  static Selection liftSelection(ISelection sel) => Selection(
    sel.selectionStartLineNumber,
    sel.selectionStartColumn,
    sel.positionLineNumber,
    sel.positionColumn,
  );

  /// `a` equals `b`.
  static bool selectionsArrEqual(List<ISelection>? a, List<ISelection>? b) {
    if (a == null || b == null) {
      return a == null && b == null;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (!selectionsEqual(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }

  /// Test if `obj` is an `ISelection`.
  static bool isISelection(Object? obj) => obj is ISelection;

  /// Create with a direction.
  static Selection createWithDirection(
    int startLineNumber,
    int startColumn,
    int endLineNumber,
    int endColumn,
    SelectionDirection direction,
  ) {
    if (direction == SelectionDirection.ltr) {
      return Selection(startLineNumber, startColumn, endLineNumber, endColumn);
    }

    return Selection(endLineNumber, endColumn, startLineNumber, startColumn);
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
