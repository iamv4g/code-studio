import 'package:collection/collection.dart';

import '../ranges/offset_range.dart';
import 'edit.dart';

/// Represents a set of replacements to an array.
/// All these replacements are applied at once.
class ArrayEdit<T>(super.replacements)
    extends BaseEdit<ArrayReplacement<T>, ArrayEdit<T>> {
  new empty() : this(const []);

  new single(ArrayReplacement<T> replacement) : this([replacement]);

  new replace(OffsetRange range, List<T> replacement)
    : this([ArrayReplacement(range, replacement)]);

  new insert(int offset, List<T> replacement)
    : this([ArrayReplacement(OffsetRange.emptyAt(offset), replacement)]);

  new delete(OffsetRange range) : this([ArrayReplacement(range, const [])]);

  @override
  ArrayEdit<T> createNew(List<ArrayReplacement<T>> replacements) =>
      ArrayEdit(replacements);

  List<T> apply(List<T> data) {
    final resultData = <T>[];
    var pos = 0;
    for (final edit in replacements) {
      resultData
        ..addAll(OffsetRange(pos, edit.replaceRange.start).slice(data))
        ..addAll(edit.newValue);
      pos = edit.replaceRange.endExclusive;
    }
    resultData.addAll(data.skip(pos));
    return resultData;
  }

  /// Creates an edit that reverts this edit.
  ArrayEdit<T> inverse(List<T> baseVal) {
    final edits = <ArrayReplacement<T>>[];
    var offset = 0;
    for (final e in replacements) {
      edits.add(
        ArrayReplacement(
          OffsetRange.ofStartAndLength(
            e.replaceRange.start + offset,
            e.newLength,
          ),
          e.replaceRange.slice(baseVal),
        ),
      );
      offset += e.lengthDelta;
    }
    return ArrayEdit(edits);
  }
}

class const ArrayReplacement<T>(super.replaceRange, final List<T> newValue)
    extends BaseReplacement<ArrayReplacement<T>> {
  @override
  bool operator ==(Object other) =>
      other is ArrayReplacement<T> &&
      replaceRange == other.replaceRange &&
      ListEquality<T>().equals(newValue, other.newValue);

  @override
  int get hashCode => Object.hash(replaceRange, Object.hashAll(newValue));

  @override
  int get newLength => newValue.length;

  @override
  ArrayReplacement<T> tryJoinTouching(ArrayReplacement<T> other) =>
      ArrayReplacement(replaceRange.joinRightTouching(other.replaceRange), [
        ...newValue,
        ...other.newValue,
      ]);

  @override
  ArrayReplacement<T> slice(
    OffsetRange newReplaceRange, [
    OffsetRange? rangeInReplacement,
  ]) => ArrayReplacement(
    newReplaceRange,
    rangeInReplacement?.slice(newValue) ?? newValue,
  );
}
