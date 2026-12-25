import 'package:meta/meta.dart';

/// A part of the original sequence that is replaced by a part of the modified
/// one. One of them can be empty.
@immutable
class const DiffChange(
  /// The position of the first element in the original sequence which this change
  /// affects.
  final int originalStart,

  /// The number of elements from the original sequence which were affected.
  final int originalLength,

  /// The position of the first element in the modified sequence which this change
  /// affects.
  final int modifiedStart,

  /// The number of elements from the modified sequence which were affected
  /// (added).
  final int modifiedLength,
) {
  /// The change of the parts from a start to an end (exclusive).
  const new between(
    int originalStart,
    int originalEnd,
    int modifiedStart,
    int modifiedEnd,
  ) : this(
        originalStart,
        originalEnd - originalStart,
        modifiedStart,
        modifiedEnd - modifiedStart,
      );

  /// The end point (exclusive) of the change in the original sequence.
  int get originalEnd => originalStart + originalLength;

  /// The end point (exclusive) of the change in the modified sequence.
  int get modifiedEnd => modifiedStart + modifiedLength;

  /// Whether [next], which comes after this change, begins where it ends. Between
  /// two changes lie as many elements in one sequence as in the other.
  bool touches(DiffChange next) => originalEnd == next.originalStart;

  /// The change from the start of this one to the end of [next].
  DiffChange join(DiffChange next) => .between(
    originalStart,
    next.originalEnd,
    modifiedStart,
    next.modifiedEnd,
  );

  @override
  bool operator ==(Object other) =>
      other is DiffChange &&
      other.originalStart == originalStart &&
      other.originalLength == originalLength &&
      other.modifiedStart == modifiedStart &&
      other.modifiedLength == modifiedLength;

  @override
  int get hashCode =>
      Object.hash(originalStart, originalLength, modifiedStart, modifiedLength);

  @override
  String toString() =>
      '[$originalStart, $originalEnd) -> [$modifiedStart, $modifiedEnd)';
}
