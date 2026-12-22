/*---------------------------------------------------------------------------------------------
 *  Copyright (c) Microsoft Corporation. All rights reserved.
 *  Licensed under the MIT License. See NOTICE in the project root for license information.
 *--------------------------------------------------------------------------------------------*/

import 'dart:math' as math;

/// A position in the editor. This interface is suitable for serialization.
abstract interface class IPosition {
  /// Line number (starts at 1).
  int get lineNumber;

  /// Column (the first character in a line is between column 1 and column 2).
  int get column;
}

/// A position in the editor.
class Position implements IPosition {
  const Position(this.lineNumber, this.column);

  @override
  final int lineNumber;

  @override
  final int column;

  /// Create a new position from this position.
  ///
  /// Upstream calls this `with`, which is a reserved word in Dart.
  Position copyWith([int? newLineNumber, int? newColumn]) {
    final lineNumber = newLineNumber ?? this.lineNumber;
    final column = newColumn ?? this.column;
    if (lineNumber == this.lineNumber && column == this.column) {
      return this;
    }
    return Position(lineNumber, column);
  }

  /// Derive a new position from this position.
  Position delta([int deltaLineNumber = 0, int deltaColumn = 0]) => copyWith(
    math.max(1, lineNumber + deltaLineNumber),
    math.max(1, column + deltaColumn),
  );

  /// Test if this position equals other position.
  bool equals(IPosition other) => equalsOf(this, other);

  /// Test if position `a` equals position `b`.
  static bool equalsOf(IPosition? a, IPosition? b) {
    if (a == null && b == null) {
      return true;
    }
    return a != null &&
        b != null &&
        a.lineNumber == b.lineNumber &&
        a.column == b.column;
  }

  /// Test if this position is before other position.
  /// If the two positions are equal, the result will be false.
  bool isBefore(IPosition other) => isBeforeOf(this, other);

  /// Test if position `a` is before position `b`.
  /// If the two positions are equal, the result will be false.
  static bool isBeforeOf(IPosition a, IPosition b) {
    if (a.lineNumber < b.lineNumber) {
      return true;
    }
    if (b.lineNumber < a.lineNumber) {
      return false;
    }
    return a.column < b.column;
  }

  /// Test if this position is before other position.
  /// If the two positions are equal, the result will be true.
  bool isBeforeOrEqual(IPosition other) => isBeforeOrEqualOf(this, other);

  /// Test if position `a` is before position `b`.
  /// If the two positions are equal, the result will be true.
  static bool isBeforeOrEqualOf(IPosition a, IPosition b) {
    if (a.lineNumber < b.lineNumber) {
      return true;
    }
    if (b.lineNumber < a.lineNumber) {
      return false;
    }
    return a.column <= b.column;
  }

  /// A function that compares positions, useful for sorting.
  static int compare(IPosition a, IPosition b) {
    // Callers pass columns beyond 32 bits, which upstream wraps with `| 0`.
    final aLineNumber = a.lineNumber.toSigned(32);
    final bLineNumber = b.lineNumber.toSigned(32);

    if (aLineNumber == bLineNumber) {
      return a.column.toSigned(32) - b.column.toSigned(32);
    }

    return aLineNumber - bLineNumber;
  }

  /// Clone this position.
  Position clone() => Position(lineNumber, column);

  /// Convert to a human-readable representation.
  @override
  String toString() => '($lineNumber,$column)';

  /// Create a `Position` from an `IPosition`.
  static Position lift(IPosition pos) => Position(pos.lineNumber, pos.column);

  /// Test if `obj` is an `IPosition`.
  static bool isIPosition(Object? obj) => obj is IPosition;

  Map<String, Object?> toJson() => {'lineNumber': lineNumber, 'column': column};
}
