import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/strings.dart';
import '../../../base/common/uint.dart';
import '../view_model/inline_decorations.dart';
import 'line_part.dart';

/// An inline decoration on a single line.
@immutable
class const LineDecoration(
  final int startColumn,
  final int endColumn,
  final String className,
  final InlineDecorationType type,
) implements Comparable<LineDecoration> {
  @override
  bool operator ==(Object other) =>
      other is LineDecoration &&
      startColumn == other.startColumn &&
      endColumn == other.endColumn &&
      className == other.className &&
      type == other.type;

  @override
  int get hashCode => Object.hash(startColumn, endColumn, className, type);

  /// The parts of [decorations] between two offsets of their line, with columns
  /// that count from [startOffset].
  static List<LineDecoration> extractWrapped(
    List<LineDecoration> decorations,
    int startOffset,
    int endOffset,
  ) => [
    for (final decoration in decorations)
      if (decoration.endColumn > startOffset + 1 &&
          decoration.startColumn < endOffset + 1)
        LineDecoration(
          math.max(1, decoration.startColumn - startOffset),
          math.min(endOffset + 1, decoration.endColumn) - startOffset,
          decoration.className,
          decoration.type,
        ),
  ];

  /// The parts of [decorations] on the line [lineNumber]. Those that are empty
  /// and only stand for a style are left out.
  static List<LineDecoration> filter(
    List<InlineDecoration> decorations, {
    required int lineNumber,
    required int minLineColumn,
    required int maxLineColumn,
  }) => [
    for (final InlineDecoration(:range, :inlineClassName, :type) in decorations)
      if (range.startLineNumber <= lineNumber &&
          range.endLineNumber >= lineNumber &&
          !(range.isEmpty &&
              (type == .regular || type == .regularAffectingLetterSpacing)))
        LineDecoration(
          range.startLineNumber == lineNumber
              ? range.startColumn
              : minLineColumn,
          range.endLineNumber == lineNumber ? range.endColumn : maxLineColumn,
          inlineClassName,
          type,
        ),
  ];

  @override
  int compareTo(LineDecoration other) {
    if (startColumn != other.startColumn) {
      return startColumn - other.startColumn;
    }
    if (endColumn != other.endColumn) {
      return endColumn - other.endColumn;
    }
    if (type != other.type) {
      return type._order - other.type._order;
    }
    return className.compareTo(other.className);
  }

  @override
  String toString() => '[$startColumn,$endColumn) $className ${type.name}';
}

extension on InlineDecorationType {
  /// Width only decorations come from injected text, which renders before any
  /// other decoration.
  int get _order => switch (this) {
    .widthOnly => 0,
    .before => 1,
    .after => 2,
    .regular => 3,
    .regularAffectingLetterSpacing => 4,
  };
}

/// A part of a line with the same decorations.
@immutable
class const DecorationSegment(
  final int startOffset,

  /// The offset of the last character, one less than [startOffset] for a
  /// segment without characters.
  final int endOffset,

  /// The names of the classes of all its decorations.
  final String className,
  final LinePartMetadata metadata,
) {
  @override
  bool operator ==(Object other) =>
      other is DecorationSegment &&
      startOffset == other.startOffset &&
      endOffset == other.endOffset &&
      className == other.className &&
      metadata == other.metadata;

  @override
  int get hashCode => Object.hash(startOffset, endOffset, className, metadata);

  @override
  String toString() => '[$startOffset,$endOffset] $className ${metadata.value}';
}

/// Splits a line into segments where decorations overlap.
///
/// [lineDecorations] are in their order, see [LineDecoration.compareTo].
List<DecorationSegment> normalizeLineDecorations(
  String lineContent,
  List<LineDecoration> lineDecorations,
) {
  if (lineDecorations.isEmpty) {
    return const [];
  }
  final segments = _Segments();
  for (final LineDecoration(:startColumn, :endColumn, :className, :type)
      in lineDecorations) {
    final startOffset = _beforePair(lineContent, startColumn - 1);
    segments
      ..closeBefore(startOffset)
      ..open(
        _beforePair(lineContent, endColumn - 1) - 1,
        className,
        switch (type) {
          .before => .pseudoBefore,
          .after => .pseudoAfter,
          _ => .none,
        },
      );
  }
  segments.closeBefore(kMaxSafeSmallInteger);
  return segments.result;
}

/// [offset], or the one before it if it is in the middle of a surrogate pair.
int _beforePair(String text, int offset) =>
    offset > 0 &&
        offset <= text.length &&
        isHighSurrogate(text.codeUnitAt(offset - 1))
    ? offset - 1
    : offset;

/// A decoration that has begun, up to the offset [stop] of its last character.
class const _OpenDecoration(
  final int stop,
  final String className,
  final LinePartMetadata metadata,
);

/// Collects the segments while going along the line.
class _Segments {
  final List<DecorationSegment> result = [];

  /// The decorations that have begun, sorted by where they end.
  final List<_OpenDecoration> _open = [];

  /// Where the next segment starts while something is open.
  late int _nextStart;

  /// Makes the segments of the open decorations up to [offset], and moves on to
  /// there.
  void closeBefore(int offset) {
    while (_open.isNotEmpty && _open.first.stop < offset) {
      final stop = _open.first.stop;
      _addSegment(stop);
      var count = 1;
      while (count < _open.length && _open[count].stop == stop) {
        count++;
      }
      _open.removeRange(0, count);
    }
    if (_open.isEmpty) {
      _nextStart = offset;
    } else if (_nextStart < offset) {
      _addSegment(offset - 1);
    }
  }

  void _addSegment(int endOffset) {
    var className = _open.first.className;
    var metadata = _open.first.metadata;
    if (_open.length > 1) {
      final names = StringBuffer(className);
      for (var i = 1; i < _open.length; i++) {
        names
          ..write(' ')
          ..write(_open[i].className);
        metadata |= _open[i].metadata;
      }
      className = names.toString();
    }
    result.add(DecorationSegment(_nextStart, endOffset, className, metadata));
    _nextStart = endOffset + 1;
  }

  void open(int stop, String className, LinePartMetadata metadata) {
    final decoration = _OpenDecoration(stop, className, metadata);
    if (_open.isEmpty || _open.last.stop <= stop) {
      _open.add(decoration);
    } else {
      // Before the first one that does not end earlier
      _open.insert(_open.indexWhere((other) => other.stop >= stop), decoration);
    }
  }
}
