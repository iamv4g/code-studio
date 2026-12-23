import 'dart:collection';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../../base/common/errors.dart';
import '../ranges/offset_range.dart';

/// A set of replacements of type [T] that are applied at once. [E] is the
/// class of the edit itself.
@immutable
abstract class BaseEdit<T extends BaseReplacement<T>, E extends BaseEdit<T, E>>(
  final List<T> replacements,
) {
  this {
    var lastEndEx = -1;
    for (final replacement in replacements) {
      if (replacement.replaceRange.start < lastEndEx) {
        throw BugIndicatingError(
          'Edits must be disjoint and sorted. '
          'Found $replacement after $lastEndEx',
        );
      }
      lastEndEx = replacement.replaceRange.endExclusive;
    }
  }

  @protected
  E createNew(List<T> replacements);

  /// Returns true if and only if this edit and the given edit are structurally
  /// equal.
  /// Note that this does not mean that the edits have the same effect on a
  /// given input!
  /// See [normalize] or `normalizeOnBase` for that.
  @override
  bool operator ==(Object other) =>
      other is BaseEdit<T, E> &&
      ListEquality<T>().equals(replacements, other.replacements);

  @override
  int get hashCode => Object.hashAll(replacements);

  @override
  String toString() => replacements.toString();

  /// Normalizes the edit by removing empty replacements and joining touching
  /// replacements (if the replacements allow joining).
  /// Two edits have an equal normalized edit if and only if they have the same
  /// effect on any input.
  ///
  /// ![](https://raw.githubusercontent.com/microsoft/vscode/refs/heads/main/src/vs/editor/common/core/edits/docs/BaseEdit_normalize.drawio.png)
  ///
  /// Invariant:
  /// ```txt
  /// (forall base: edit.apply(base) == other.apply(base)) <-> edit.normalize() == other.normalize()
  /// ```
  /// and
  /// ```txt
  /// forall base: edit.apply(base) == edit.normalize().apply(base)
  /// ```
  E normalize() {
    final newReplacements = <T>[];
    T? lastReplacement;
    for (final r in replacements) {
      if (r.isEmpty) {
        continue;
      }
      if (lastReplacement != null &&
          lastReplacement.replaceRange.endExclusive == r.replaceRange.start) {
        final joined = lastReplacement.tryJoinTouching(r);
        if (joined != null) {
          lastReplacement = joined;
          continue;
        }
      }

      if (lastReplacement != null) {
        newReplacements.add(lastReplacement);
      }
      lastReplacement = r;
    }

    if (lastReplacement != null) {
      newReplacements.add(lastReplacement);
    }
    return createNew(newReplacements);
  }

  /// Combines two edits into one with the same effect.
  ///
  /// ![](https://raw.githubusercontent.com/microsoft/vscode/refs/heads/main/src/vs/editor/common/core/edits/docs/BaseEdit_compose.drawio.png)
  ///
  /// Invariant:
  /// ```txt
  /// other.apply(edit.apply(s0)) == edit.compose(other).apply(s0)
  /// ```
  E compose(E other) {
    final edits1 = normalize();
    final edits2 = other.normalize();

    if (edits1.isEmpty) {
      return edits2;
    }
    if (edits2.isEmpty) {
      return edits1;
    }

    final edit1Queue = Queue<T>.of(edits1.replacements);
    final result = <T>[];

    var edit1ToEdit2 = 0;

    for (final r2 in edits2.replacements) {
      // Copy over edit1 unmodified until it touches edit2.
      while (edit1Queue.isNotEmpty) {
        final r1 = edit1Queue.first;
        if (r1.replaceRange.start + edit1ToEdit2 + r1.newLength >=
            r2.replaceRange.start) {
          break;
        }
        edit1Queue.removeFirst();

        result.add(r1);
        edit1ToEdit2 += r1.lengthDelta;
      }

      final firstEdit1ToEdit2 = edit1ToEdit2;
      T? firstIntersecting; // or touching
      T? lastIntersecting; // or touching

      while (edit1Queue.isNotEmpty) {
        final r1 = edit1Queue.first;
        if (r1.replaceRange.start + edit1ToEdit2 >
            r2.replaceRange.endExclusive) {
          break;
        }
        // else we intersect, because the new end of edit1 is after or equal to
        // our start

        firstIntersecting ??= r1;
        lastIntersecting = r1;
        edit1Queue.removeFirst();

        edit1ToEdit2 += r1.lengthDelta;
      }

      if (firstIntersecting == null || lastIntersecting == null) {
        result.add(r2.delta(-edit1ToEdit2));
      } else {
        final newReplaceRangeStart = math.min(
          firstIntersecting.replaceRange.start,
          r2.replaceRange.start - firstEdit1ToEdit2,
        );

        final prefixLength =
            r2.replaceRange.start -
            (firstIntersecting.replaceRange.start + firstEdit1ToEdit2);
        if (prefixLength > 0) {
          final prefix = firstIntersecting.slice(
            OffsetRange.emptyAt(newReplaceRangeStart),
            OffsetRange(0, prefixLength),
          );
          result.add(prefix);
        }
        final suffixLength =
            (lastIntersecting.replaceRange.endExclusive + edit1ToEdit2) -
            r2.replaceRange.endExclusive;
        if (suffixLength > 0) {
          final e = lastIntersecting.slice(
            OffsetRange.emptyAt(lastIntersecting.replaceRange.endExclusive),
            OffsetRange(
              lastIntersecting.newLength - suffixLength,
              lastIntersecting.newLength,
            ),
          );
          edit1Queue.addFirst(e);
          edit1ToEdit2 -= e.lengthDelta;
        }

        final newReplaceRange = OffsetRange(
          newReplaceRangeStart,
          r2.replaceRange.endExclusive - edit1ToEdit2,
        );
        final middle = r2.slice(newReplaceRange, OffsetRange(0, r2.newLength));
        result.add(middle);
      }
    }

    result.addAll(edit1Queue);

    return createNew(result).normalize();
  }

  /// Splits the edit into one with the replacements for which [shouldBeInE1]
  /// returns true, and one with the others, to be applied after it.
  ({E e1, E e2}) decomposeSplit(bool Function(T repl) shouldBeInE1) {
    final e1 = <T>[];
    final e2 = <T>[];

    var e2delta = 0;
    for (final edit in replacements) {
      if (shouldBeInE1(edit)) {
        e1.add(edit);
        e2delta += edit.lengthDelta;
      } else {
        e2.add(edit.delta(e2delta));
      }
    }
    return (e1: createNew(e1), e2: createNew(e2));
  }

  /// Returns the range of each replacement in the applied value.
  List<OffsetRange> get newRanges {
    final ranges = <OffsetRange>[];
    var offset = 0;
    for (final e in replacements) {
      ranges.add(
        OffsetRange.ofStartAndLength(
          e.replaceRange.start + offset,
          e.newLength,
        ),
      );
      offset += e.lengthDelta;
    }
    return ranges;
  }

  OffsetRange? get joinedReplaceRange => replacements.isEmpty
      ? null
      : replacements.first.replaceRange.join(replacements.last.replaceRange);

  bool get isEmpty => replacements.isEmpty;

  int get lengthDelta =>
      replacements.fold(0, (sum, replacement) => sum + replacement.lengthDelta);

  int getNewDataLength(int dataLength) => dataLength + lengthDelta;

  int applyToOffset(int originalOffset) {
    var accumulatedDelta = 0;
    for (final r in replacements) {
      if (r.replaceRange.start <= originalOffset) {
        if (originalOffset < r.replaceRange.endExclusive) {
          // the offset is in the replaced range
          return r.replaceRange.start + accumulatedDelta;
        }
        accumulatedDelta += r.lengthDelta;
      } else {
        break;
      }
    }
    return originalOffset + accumulatedDelta;
  }

  OffsetRange applyToOffsetRange(OffsetRange originalRange) => OffsetRange(
    applyToOffset(originalRange.start),
    applyToOffset(originalRange.endExclusive),
  );

  int applyInverseToOffset(int postEditsOffset) {
    var accumulatedDelta = 0;
    for (final edit in replacements) {
      final editLength = edit.newLength;
      if (edit.replaceRange.start <= postEditsOffset - accumulatedDelta) {
        if (postEditsOffset - accumulatedDelta <
            edit.replaceRange.start + editLength) {
          // the offset is in the replaced range
          return edit.replaceRange.start;
        }
        accumulatedDelta += edit.lengthDelta;
      } else {
        break;
      }
    }
    return postEditsOffset - accumulatedDelta;
  }

  /// Return null if the originalOffset is within an edit
  int? applyToOffsetOrNull(int originalOffset) {
    var accumulatedDelta = 0;
    for (final edit in replacements) {
      if (edit.replaceRange.start <= originalOffset) {
        if (originalOffset < edit.replaceRange.endExclusive) {
          // the offset is in the replaced range
          return null;
        }
        accumulatedDelta += edit.lengthDelta;
      } else {
        break;
      }
    }
    return originalOffset + accumulatedDelta;
  }

  /// Return null if the originalRange is within an edit
  OffsetRange? applyToOffsetRangeOrNull(OffsetRange originalRange) {
    final start = applyToOffsetOrNull(originalRange.start);
    if (start == null) {
      return null;
    }
    final end = applyToOffsetOrNull(originalRange.endExclusive);
    if (end == null) {
      return null;
    }
    return OffsetRange(start, end);
  }
}

/// The replacement of a range by something with a length. [T] is the class of
/// the replacement itself.
@immutable
abstract class const BaseReplacement<T extends BaseReplacement<T>>(
  /// The range to be replaced.
  final OffsetRange replaceRange,
) {
  int get newLength;

  /// Precondition: `replaceRange.endExclusive == other.replaceRange.start`
  T? tryJoinTouching(T other);

  /// A replacement of [newReplaceRange] by the part [rangeInReplacement] of
  /// the new value, or by all of it.
  T slice(OffsetRange newReplaceRange, [OffsetRange? rangeInReplacement]);

  T delta(int offset) =>
      slice(replaceRange.delta(offset), OffsetRange(0, newLength));

  int get lengthDelta => newLength - replaceRange.length;

  @override
  bool operator ==(Object other);

  @override
  int get hashCode;

  @override
  String toString() => '{ $replaceRange -> $newLength }';

  bool get isEmpty => newLength == 0 && replaceRange.length == 0;

  OffsetRange get rangeAfterReplace =>
      OffsetRange.ofStartAndLength(replaceRange.start, newLength);
}

/// An edit that needs no class of its own.
class Edit<T extends BaseReplacement<T>>(super.replacements)
    extends BaseEdit<T, Edit<T>> {
  new empty() : this(const []);

  new single(T replacement) : this([replacement]);

  @override
  Edit<T> createNew(List<T> replacements) => Edit(replacements);
}

/// Only the length of the new value, with an [annotation]. Two that touch are
/// joined if their annotations are equal.
class const AnnotationReplacement<A>(
  super.replaceRange,
  @override final int newLength,
  final A annotation,
) extends BaseReplacement<AnnotationReplacement<A>> {
  @override
  bool operator ==(Object other) =>
      other is AnnotationReplacement<A> &&
      replaceRange == other.replaceRange &&
      newLength == other.newLength &&
      annotation == other.annotation;

  @override
  int get hashCode => Object.hash(replaceRange, newLength, annotation);

  @override
  AnnotationReplacement<A>? tryJoinTouching(AnnotationReplacement<A> other) {
    if (annotation != other.annotation) {
      return null;
    }
    return AnnotationReplacement(
      replaceRange.joinRightTouching(other.replaceRange),
      newLength + other.newLength,
      annotation,
    );
  }

  @override
  AnnotationReplacement<A> slice(
    OffsetRange newReplaceRange, [
    OffsetRange? rangeInReplacement,
  ]) => AnnotationReplacement(
    newReplaceRange,
    rangeInReplacement?.length ?? newLength,
    annotation,
  );
}
