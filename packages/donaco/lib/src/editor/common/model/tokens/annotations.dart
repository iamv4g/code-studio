import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/arrays.dart';
import '../../core/edits/string_edit.dart';
import '../../core/ranges/offset_range.dart';

/// Something that is known about a range of a text.
///
/// In an [AnnotationsUpdate], an [annotation] that is null takes away what the
/// range had.
@immutable
class const Annotation<T>(final OffsetRange range, final T annotation) {
  @override
  bool operator ==(Object other) =>
      other is Annotation &&
      range == other.range &&
      annotation == other.annotation;

  @override
  int get hashCode => Object.hash(range, annotation);

  @override
  String toString() => '$range: $annotation';
}

abstract interface class IAnnotatedString<T extends Object> {
  /// Set annotations for a specific line.
  /// Annotations should be sorted and non-overlapping.
  void setAnnotations(AnnotationsUpdate<T> annotations);

  /// Return annotations intersecting with the given offset range.
  List<Annotation<T>> getAnnotationsIntersecting(OffsetRange range);

  /// Get all the annotations. Method is used for testing.
  List<Annotation<T>> getAllAnnotations();

  /// Apply a string edit to the annotated string.
  ///
  /// Returns the annotations that were deleted (became empty) as a result of
  /// the edit.
  List<Annotation<T>> applyEdit(StringEdit edit);

  /// Clone the annotated string.
  IAnnotatedString<T> clone();
}

class AnnotatedString<T extends Object>([
  List<Annotation<T>> annotations = const [],
]) implements IAnnotatedString<T> {
  /// Annotations are non intersecting and contiguous in the list.
  List<Annotation<T>> _annotations = [...annotations];

  bool get isEmpty => _annotations.isEmpty;

  /// Set annotations for a specific range.
  /// Annotations should be sorted and non-overlapping.
  /// If the annotation value is null, the annotation is removed.
  @override
  void setAnnotations(AnnotationsUpdate<T> annotations) {
    for (final Annotation(:range, :annotation) in annotations.annotations) {
      _annotations.replaceRange(
        _getStartIndexOfIntersectingAnnotation(range.start),
        _getEndIndexOfIntersectingAnnotation(range.endExclusive),
        [if (annotation != null) Annotation(range, annotation)],
      );
    }
  }

  /// Returns all annotations that intersect with the given offset range.
  @override
  List<Annotation<T>> getAnnotationsIntersecting(OffsetRange range) =>
      _annotations.sublist(
        _getStartIndexOfIntersectingAnnotation(range.start),
        _getEndIndexOfIntersectingAnnotation(range.endExclusive),
      );

  int _getStartIndexOfIntersectingAnnotation(int offset) {
    // Find index to the left of the offset
    final index = binarySearch2(
      _annotations.length,
      (index) => _annotations[index].range.start - offset,
    );
    if (index >= 0) {
      // Also include the annotation before one that is empty
      return _annotations[index].range.isEmpty ? math.max(0, index - 1) : index;
    }
    final next = -(index + 1);
    return next > 0 && offset < _annotations[next - 1].range.endExclusive
        ? next - 1
        : next;
  }

  int _getEndIndexOfIntersectingAnnotation(int offset) {
    // Find index to the right of the offset
    final index = binarySearch2(
      _annotations.length,
      (index) => _annotations[index].range.endExclusive - offset,
    );
    // The first annotation that does not end before the offset or at it. Also
    // include it if it contains the offset or starts at it (touching boundary)
    final next = index >= 0 ? index + 1 : -(index + 1);
    return next < _annotations.length &&
            _annotations[next].range.start <= offset
        ? next + 1
        : next;
  }

  /// Returns a copy of all annotations.
  @override
  List<Annotation<T>> getAllAnnotations() => [..._annotations];

  /// Applies a string edit to the annotated string, updating annotation ranges
  /// accordingly.
  ///
  /// Returns the annotations that were deleted (became empty) as a result of
  /// the edit.
  @override
  List<Annotation<T>> applyEdit(StringEdit edit) {
    final (:kept, :deleted) = _applyEdit(_annotations, edit);
    _annotations = kept;
    return deleted;
  }

  /// Creates a shallow clone of this annotated string.
  @override
  AnnotatedString<T> clone() => AnnotatedString(_annotations);
}

/// Moves [annotations] as [edit] moves the text they are on, and tells those
/// that became empty from the others.
({List<Annotation<T>> kept, List<Annotation<T>> deleted}) _applyEdit<T>(
  List<Annotation<T>> annotations,
  StringEdit edit,
) {
  // treat edits as deletion of the replace range and then as insertion that
  // extends the first range

  final kept = <Annotation<T>>[];
  final deleted = <Annotation<T>>[];
  var offset = 0;

  void addMoved(Annotation<T> annotation) =>
      (annotation.range.isEmpty ? deleted : kept).add(
        Annotation(annotation.range.delta(offset), annotation.annotation),
      );

  /// The annotations that are still to come, the next one last.
  final rest = [...annotations.reversed];

  for (final StringReplacement(:replaceRange, :newText) in edit.replacements) {
    // ranges before the current edit
    while (rest.isNotEmpty &&
        rest.last.range.endExclusive < replaceRange.start) {
      addMoved(rest.removeLast());
    }

    final intersecting = <Annotation<T>>[];
    while (rest.isNotEmpty &&
        rest.last.range.intersectsOrTouches(replaceRange)) {
      intersecting.add(rest.removeLast());
    }

    final lengthDelta = newText.length - replaceRange.length;
    for (var i = intersecting.length - 1; i >= 0; i--) {
      final Annotation(:range, :annotation) = intersecting[i];
      // Inserted text will extend the first intersecting annotation, if the
      // edit truly overlaps it
      final shouldExtend =
          i == 0 &&
          replaceRange.endExclusive > range.start &&
          replaceRange.start < range.endExclusive;
      // Annotation shrinks by the overlap then grows with the new text length
      final length =
          range.length -
          range.intersectionLength(replaceRange) +
          (shouldExtend ? newText.length : 0);
      // If the annotation starts after the edit start, shift left to the edit
      // start position. If annotation shouldn't be extended AND it is after or
      // on edit start, move it after the newly inserted text
      final start =
          math.min(range.start, replaceRange.start) +
          (!shouldExtend && range.start >= replaceRange.start
              ? newText.length
              : 0);

      // The offset below already has the change of this edit. Because the
      // annotation goes back to the others, to which it is added again, it is
      // taken away here so as to not double count it.
      rest.add(
        Annotation(
          OffsetRange.ofStartAndLength(start - lengthDelta, length),
          annotation,
        ),
      );
    }

    offset += lengthDelta;
  }

  rest.reversed.forEach(addMoved);
  return (kept: kept, deleted: deleted);
}

/// Annotations to set, and ranges to take them away from.
///
/// They should be sorted and non-overlapping.
class AnnotationsUpdate<T extends Object>(
  var List<Annotation<T?>> _annotations,
) {
  List<Annotation<T?>> get annotations => _annotations;

  /// Moves the annotations as [edit] moves the text they are on, and drops
  /// those that become empty.
  void rebase(StringEdit edit) =>
      _annotations = _applyEdit(_annotations, edit).kept;
}
