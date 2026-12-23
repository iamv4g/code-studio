import '../ranges/offset_range.dart';
import 'edit.dart';

/// Like a normal edit, but only captures the length information.
class LengthEdit(super.replacements)
    extends BaseEdit<LengthReplacement, LengthEdit> {
  static final LengthEdit empty = LengthEdit(const []);

  /// Takes an edit with any kind of replacements.
  new fromEdit(BaseEdit<BaseReplacement<dynamic>, dynamic> edit)
    : this([
        for (final r in edit.replacements)
          LengthReplacement(r.replaceRange, r.newLength),
      ]);

  new single(LengthReplacement replacement) : this([replacement]);

  new replace(OffsetRange range, int newLength)
    : this([LengthReplacement(range, newLength)]);

  new insert(int offset, int newLength)
    : this([LengthReplacement(OffsetRange.emptyAt(offset), newLength)]);

  new delete(OffsetRange range) : this([LengthReplacement(range, 0)]);

  static LengthEdit composeAll(Iterable<LengthEdit> edits) =>
      edits.fold(empty, (e, edit) => e.compose(edit));

  /// Creates an edit that reverts this edit.
  LengthEdit inverse() {
    final edits = <LengthReplacement>[];
    var offset = 0;
    for (final e in replacements) {
      edits.add(
        LengthReplacement(
          OffsetRange.ofStartAndLength(
            e.replaceRange.start + offset,
            e.newLength,
          ),
          e.replaceRange.length,
        ),
      );
      offset += e.lengthDelta;
    }
    return LengthEdit(edits);
  }

  @override
  LengthEdit createNew(List<LengthReplacement> replacements) =>
      LengthEdit(replacements);

  /// Applies this edit to [arr], where each new item is [fillItem].
  List<T> applyArray<T>(List<T> arr, T fillItem) {
    final newArr = <T>[];

    var srcPos = 0;

    for (final replacement in replacements) {
      // Copy items before the current replacement
      newArr.addAll(arr.getRange(srcPos, replacement.replaceRange.start));

      // Skip the replaced items in the source array
      srcPos = replacement.replaceRange.endExclusive;

      // Fill with the provided fillItem for insertions
      for (var i = 0; i < replacement.newLength; i++) {
        newArr.add(fillItem);
      }
    }

    // Copy any remaining items from the original array
    newArr.addAll(arr.skip(srcPos));

    return newArr;
  }
}

class const LengthReplacement(super.replaceRange, @override final int newLength)
    extends BaseReplacement<LengthReplacement> {
  new create(int startOffset, int endOffsetExclusive, int newLength)
    : this(OffsetRange(startOffset, endOffsetExclusive), newLength);

  @override
  bool operator ==(Object other) =>
      other is LengthReplacement &&
      replaceRange == other.replaceRange &&
      newLength == other.newLength;

  @override
  int get hashCode => Object.hash(replaceRange, newLength);

  @override
  LengthReplacement tryJoinTouching(LengthReplacement other) =>
      LengthReplacement(
        replaceRange.joinRightTouching(other.replaceRange),
        newLength + other.newLength,
      );

  @override
  LengthReplacement slice(
    OffsetRange newReplaceRange, [
    OffsetRange? rangeInReplacement,
  ]) => LengthReplacement(
    newReplaceRange,
    rangeInReplacement?.length ?? newLength,
  );

  @override
  String toString() =>
      '[${replaceRange.start}, +${replaceRange.length}) -> +$newLength}';
}
