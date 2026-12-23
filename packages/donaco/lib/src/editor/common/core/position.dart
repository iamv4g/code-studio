import 'dart:math' as math;

import 'package:meta/meta.dart';

/// A position in the editor.
///
/// It also takes the place of upstream's `IPosition`.
@immutable
class const Position(
  /// Line number (starts at 1).
  final int lineNumber,

  /// Column (the first character in a line is between column 1 and column 2).
  final int column,
) implements Comparable<Position> {
  /// Create a new position from this position.
  ///
  /// Upstream calls this `with`, which is a reserved word in Dart.
  Position copyWith({int? lineNumber, int? column}) {
    lineNumber ??= this.lineNumber;
    column ??= this.column;
    if (lineNumber == this.lineNumber && column == this.column) {
      return this;
    }
    return Position(lineNumber, column);
  }

  /// Derive a new position from this position.
  Position delta([int deltaLineNumber = 0, int deltaColumn = 0]) => copyWith(
    lineNumber: math.max(1, lineNumber + deltaLineNumber),
    column: math.max(1, column + deltaColumn),
  );

  /// Test if this position equals other position.
  @override
  bool operator ==(Object other) =>
      other is Position &&
      lineNumber == other.lineNumber &&
      column == other.column;

  @override
  int get hashCode => Object.hash(lineNumber, column);

  /// Test if this position is before other position.
  /// If the two positions are equal, the result will be false.
  bool isBefore(Position other) {
    if (lineNumber < other.lineNumber) {
      return true;
    }
    if (other.lineNumber < lineNumber) {
      return false;
    }
    return column < other.column;
  }

  /// Test if this position is before other position.
  /// If the two positions are equal, the result will be true.
  bool isBeforeOrEqual(Position other) {
    if (lineNumber < other.lineNumber) {
      return true;
    }
    if (other.lineNumber < lineNumber) {
      return false;
    }
    return column <= other.column;
  }

  /// Compares positions, useful for sorting.
  @override
  int compareTo(Position other) {
    // Callers pass columns beyond 32 bits, which upstream wraps with `| 0`.
    final aLineNumber = lineNumber.toSigned(32);
    final bLineNumber = other.lineNumber.toSigned(32);

    if (aLineNumber == bLineNumber) {
      return column.toSigned(32) - other.column.toSigned(32);
    }

    return aLineNumber - bLineNumber;
  }

  /// Convert to a human-readable representation.
  @override
  String toString() => '($lineNumber,$column)';

  Map<String, Object?> toJson() => {'lineNumber': lineNumber, 'column': column};
}
