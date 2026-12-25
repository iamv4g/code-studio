import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../../../base/common/errors.dart';
import '../../../../../base/common/js_number.dart';
import '../../../core/ranges/offset_range.dart';

/// What a diff algorithm found: the parts of two sequences that differ.
class const DiffAlgorithmResult(
  final List<SequenceDiff> diffs, {

  /// Indicates if the time out was reached.
  /// In that case, the diffs might be an approximation and the user should be
  /// asked to rerun the diff with more time.
  required final bool hitTimeout,
}) {
  /// Everything differs.
  new trivial(ISequence seq1, ISequence seq2, {bool hitTimeout = false})
    : this([
        SequenceDiff(
          OffsetRange.ofLength(seq1.elements.length),
          OffsetRange.ofLength(seq2.elements.length),
        ),
      ], hitTimeout: hitTimeout);
}

/// A part of the first sequence that the second one has replaced by another.
class const SequenceDiff(
  final OffsetRange seq1Range,
  final OffsetRange seq2Range,
) {
  new fromOffsetPairs(OffsetPair start, OffsetPair endExclusive)
    : this(
        OffsetRange(start.offset1, endExclusive.offset1),
        OffsetRange(start.offset2, endExclusive.offset2),
      );

  /// The parts between the [sequenceDiffs], also those that are empty, for a
  /// first sequence of [seq1Length] elements.
  static List<SequenceDiff> invert(
    List<SequenceDiff> sequenceDiffs,
    int seq1Length,
  ) {
    final result = <SequenceDiff>[];
    var last = OffsetPair.zero;
    for (final diff in sequenceDiffs) {
      result.add(.fromOffsetPairs(last, diff.starts));
      last = diff.endExclusives;
    }
    return result..add(
      .fromOffsetPairs(
        last,
        OffsetPair(seq1Length, last.offset2 - last.offset1 + seq1Length),
      ),
    );
  }

  SequenceDiff swap() => SequenceDiff(seq2Range, seq1Range);

  @override
  String toString() => '$seq1Range <-> $seq2Range';

  SequenceDiff join(SequenceDiff other) => SequenceDiff(
    seq1Range.join(other.seq1Range),
    seq2Range.join(other.seq2Range),
  );

  SequenceDiff delta(int offset) => offset == 0
      ? this
      : SequenceDiff(seq1Range.delta(offset), seq2Range.delta(offset));

  SequenceDiff deltaStart(int offset) => offset == 0
      ? this
      : SequenceDiff(
          seq1Range.deltaStart(offset),
          seq2Range.deltaStart(offset),
        );

  SequenceDiff deltaEnd(int offset) => offset == 0
      ? this
      : SequenceDiff(seq1Range.deltaEnd(offset), seq2Range.deltaEnd(offset));

  /// Null when the ranges of one of the sequences do not even touch.
  SequenceDiff? intersect(SequenceDiff other) => switch ((
    seq1Range.intersect(other.seq1Range),
    seq2Range.intersect(other.seq2Range),
  )) {
    (final i1?, final i2?) => SequenceDiff(i1, i2),
    _ => null,
  };

  OffsetPair get starts => OffsetPair(seq1Range.start, seq2Range.start);

  OffsetPair get endExclusives =>
      OffsetPair(seq1Range.endExclusive, seq2Range.endExclusive);
}

/// An offset in each of two sequences.
@immutable
class const OffsetPair(final int offset1, final int offset2) {
  static const zero = OffsetPair(0, 0);
  static const max = OffsetPair(kMaxSafeInteger, kMaxSafeInteger);

  @override
  String toString() => '$offset1 <-> $offset2';

  OffsetPair delta(int offset) =>
      offset == 0 ? this : OffsetPair(offset1 + offset, offset2 + offset);

  @override
  bool operator ==(Object other) =>
      other is OffsetPair &&
      offset1 == other.offset1 &&
      offset2 == other.offset2;

  @override
  int get hashCode => Object.hash(offset1, offset2);
}

/// What a diff algorithm compares.
abstract interface class ISequence {
  /// A number for each element. Those of equal elements are equal.
  Int32List get elements;

  /// The higher the score, the better the sequence can be split before the
  /// element at [offset].
  /// Is used to optimize insertions.
  /// Must not be negative.
  int getBoundaryScore(int offset);

  /// For line sequences, [elements] has a number for the trimmed line.
  /// This however checks equality for the original lines.
  /// It prevents shifting to less matching lines.
  bool isStronglyEqual(int offset1, int offset2);
}

/// The time that a computation may take.
abstract interface class ITimeout {
  bool get isValid;
}

class const InfiniteTimeout() implements ITimeout {
  @override
  bool get isValid => true;
}

/// Ends [_timeout] after it was made, and stays at its end.
class DateTimeout(
  final Duration _timeout, {

  /// For tests.
  Stopwatch? stopwatch,
}) implements ITimeout {
  final Stopwatch _stopwatch = (stopwatch ?? Stopwatch())..start();
  bool _isValid = true;

  this {
    if (_timeout <= .zero) {
      throw BugIndicatingError('timeout must be positive');
    }
  }

  @override
  bool get isValid => _isValid = _isValid && _stopwatch.elapsed < _timeout;
}
