import 'package:meta/meta.dart';

import '../../../../base/common/arrays_find.dart';
import '../position.dart';
import '../range.dart';
import '../text/text_length.dart';

/// Represents a list of mappings of ranges from one document to another.
class const RangeMapping(final List<SingleRangeMapping> mappings) {
  PositionOrRange mapPosition(Position position) {
    final mapping = findLastMonotonous(
      mappings,
      (m) => m.original.startPosition.isBeforeOrEqual(position),
    );
    if (mapping == null) {
      return MappedPosition(position);
    }
    if (mapping.original.containsPosition(position)) {
      return MappedRange(mapping.modified);
    }
    final l = TextLength.betweenPositions(
      mapping.original.endPosition,
      position,
    );
    return MappedPosition(l.addToPosition(mapping.modified.endPosition));
  }

  Range mapRange(Range range) => Range.fromPositions(
    switch (mapPosition(range.startPosition)) {
      MappedPosition(:final position) => position,
      MappedRange(:final range) => range.startPosition,
    },
    switch (mapPosition(range.endPosition)) {
      MappedPosition(:final position) => position,
      MappedRange(:final range) => range.endPosition,
    },
  );

  RangeMapping reverse() =>
      RangeMapping([for (final mapping in mappings) mapping.reverse()]);
}

@immutable
class const SingleRangeMapping(final Range original, final Range modified) {
  SingleRangeMapping reverse() => SingleRangeMapping(modified, original);

  @override
  String toString() => '$original -> $modified';
}

/// Where a position ends up: at a position, or inside a range that changed.
sealed class const PositionOrRange();

final class const MappedPosition(final Position position)
    extends PositionOrRange;

final class const MappedRange(final Range range) extends PositionOrRange;
