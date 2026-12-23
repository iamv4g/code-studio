import 'dart:collection';

import 'before_edit_position_mapper.dart';
import 'length.dart';

/// Returns the edits that do the same as those of [first] and then those of
/// [second].
List<TextEditInfo> combineTextEditInfos(
  List<TextEditInfo> first,
  List<TextEditInfo> second,
) {
  if (first.isEmpty) {
    return second;
  }
  if (second.isEmpty) {
    return first;
  }

  // s0: the state before any edits
  // s1: the state after the first edits, but before the second edits
  // s2: the state after both edits
  final s0ToS1 = Queue.of(_toLengthMappings(first));
  final result = <TextEditInfo>[];
  var s0Offset = Length.zero;

  void pushEdit(Length s0Length, Length newLength) {
    final startOffset = s0Offset;
    s0Offset = s0Offset.add(s0Length);
    if (result.isNotEmpty && result.last.endOffset == startOffset) {
      final last = result.removeLast();
      result.add(
        TextEditInfo(last.startOffset, s0Offset, last.newLength.add(newLength)),
      );
    } else {
      result.add(TextEditInfo(startOffset, s0Offset, newLength));
    }
  }

  void copyFirst(Iterable<_LengthMapping> mappings) {
    for (final mapping in mappings) {
      if (mapping.modified) {
        pushEdit(mapping.lengthBefore, mapping.lengthAfter);
      } else {
        s0Offset = s0Offset.add(mapping.lengthBefore);
      }
    }
  }

  for (final s1ToS2 in _toLengthMappings(second)) {
    final mappings = _takeLengthAfter(s0ToS1, s1ToS2.lengthBefore);
    if (s1ToS2.modified) {
      pushEdit(
        Length.sum(mappings, (mapping) => mapping.lengthBefore),
        s1ToS2.lengthAfter,
      );
    } else {
      copyFirst(mappings);
    }
  }
  copyFirst(s0ToS1);

  return result;
}

/// Takes mappings from the start of [queue] that have [length] after the edits,
/// and splits the last one if it is longer.
List<_LengthMapping> _takeLengthAfter(
  Queue<_LengthMapping> queue,
  Length length,
) {
  final result = <_LengthMapping>[];
  while (queue.isNotEmpty && !length.isZero) {
    final (item, rest) = queue.removeFirst().splitAt(length);
    if (rest != null) {
      queue.addFirst(rest);
    }
    result.add(item);
    length = item.lengthAfter.lengthDiffNonNegative(length);
  }
  if (!length.isZero) {
    result.add(_LengthMapping.unmodified(length));
  }
  return result;
}

/// The parts of a text, those that the edits leave alone and those that they
/// replace. The text after the last edit is not there.
List<_LengthMapping> _toLengthMappings(List<TextEditInfo> edits) {
  final result = <_LengthMapping>[];
  var lastOffset = Length.zero;
  for (final edit in edits) {
    final space = lastOffset.lengthDiffNonNegative(edit.startOffset);
    if (!space.isZero) {
      result.add(.unmodified(space));
    }
    result.add(
      .modified(
        edit.startOffset.lengthDiffNonNegative(edit.endOffset),
        edit.newLength,
      ),
    );
    lastOffset = edit.endOffset;
  }
  return result;
}

class const _LengthMapping._(
  final Length lengthBefore,
  final Length lengthAfter, {

  /// If false, [lengthBefore] and [lengthAfter] are equal.
  required final bool modified,
}) {
  const new modified(Length lengthBefore, Length lengthAfter)
    : this._(lengthBefore, lengthAfter, modified: true);

  const new unmodified(Length length) : this._(length, length, modified: false);

  /// Splits this after [length], a part of [lengthAfter].
  (_LengthMapping, _LengthMapping?) splitAt(Length length) {
    final rest = length.lengthDiffNonNegative(lengthAfter);
    if (rest.isZero) {
      return (this, null);
    }
    return modified
        ? (.modified(lengthBefore, length), .modified(.zero, rest))
        : (.unmodified(length), .unmodified(rest));
  }
}
