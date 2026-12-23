import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../../base/common/assert.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/js_number.dart';
import '../../../../base/common/strings.dart';
import '../edit_operation.dart';
import '../position.dart';
import '../range.dart';
import '../ranges/range_mapping.dart';
import '../text/abstract_text.dart';
import '../text/text_length.dart';
import 'string_edit.dart';

/// A set of replacements by position. All of them are applied at once.
@immutable
class TextEdit(final List<TextReplacement> replacements) {
  this {
    assertFn(
      () => checkAdjacentItems(
        replacements,
        (a, b) => a.range.endPosition.isBeforeOrEqual(b.range.startPosition),
      ),
    );
  }

  /// Takes an edit with any kind of string replacements.
  new fromStringEdit(
    BaseStringEdit<BaseStringReplacement<dynamic>, dynamic> edit,
    AbstractText initialState,
  ) : this([
        for (final e in edit.replacements)
          TextReplacement.fromStringReplacement(e, initialState),
      ]);

  new replace(Range originalRange, String newText)
    : this([TextReplacement(originalRange, newText)]);

  new delete(Range range) : this([TextReplacement.delete(range)]);

  new insert(Position position, String newText)
    : this([TextReplacement(Range.fromPositions(position), newText)]);

  factory fromParallelReplacementsUnsorted(List<TextReplacement> replacements) {
    // Upstream's sort keeps the order of equal items, `List.sort` does not.
    final r = [...replacements];
    mergeSort(
      r,
      compare: (a, b) => Range.compareRangesUsingStarts(a.range, b.range),
    );
    return TextEdit(r);
  }

  /// Joins touching edits and removes empty edits.
  TextEdit normalize() {
    final result = <TextReplacement>[];
    Range? range;
    // Each `+` of two strings would copy them on the VM.
    var text = StringBuffer();
    void add() {
      if (range case final range?) {
        result.add(TextReplacement(range, text.toString()));
      }
    }

    for (final r in replacements) {
      if (range != null && range.endPosition == r.range.startPosition) {
        range = range.plusRange(r.range);
        text.write(r.text);
      } else if (!r.isEmpty) {
        add();
        range = r.range;
        text = StringBuffer(r.text);
      }
    }
    add();
    return TextEdit(result);
  }

  /// Where [position] is after this edit: at a position, or in the range of a
  /// new text.
  PositionOrRange mapPosition(Position position) {
    var lineDelta = 0;
    var curLine = 0;
    var columnDeltaInCurLine = 0;

    for (final replacement in replacements) {
      final start = replacement.range.startPosition;

      if (position.isBeforeOrEqual(start)) {
        break;
      }

      final end = replacement.range.endPosition;
      final len = TextLength.ofText(replacement.text);
      if (position.isBefore(end)) {
        final startPos = Position(
          start.lineNumber + lineDelta,
          start.column +
              (start.lineNumber + lineDelta == curLine
                  ? columnDeltaInCurLine
                  : 0),
        );
        final endPos = len.addToPosition(startPos);
        return MappedRange(_rangeFromPositions(startPos, endPos));
      }

      if (start.lineNumber + lineDelta != curLine) {
        columnDeltaInCurLine = 0;
      }

      lineDelta +=
          len.lineCount -
          (replacement.range.endLineNumber - replacement.range.startLineNumber);

      if (len.lineCount == 0) {
        if (end.lineNumber != start.lineNumber) {
          columnDeltaInCurLine += len.columnCount - (end.column - 1);
        } else {
          columnDeltaInCurLine += len.columnCount - (end.column - start.column);
        }
      } else {
        columnDeltaInCurLine = len.columnCount;
      }
      curLine = end.lineNumber + lineDelta;
    }

    return MappedPosition(
      Position(
        position.lineNumber + lineDelta,
        position.column +
            (position.lineNumber + lineDelta == curLine
                ? columnDeltaInCurLine
                : 0),
      ),
    );
  }

  Range mapRange(Range range) => _rangeFromPositions(
    switch (mapPosition(range.startPosition)) {
      MappedPosition(:final position) => position,
      MappedRange(:final range) => range.startPosition,
    },
    switch (mapPosition(range.endPosition)) {
      MappedPosition(:final position) => position,
      MappedRange(:final range) => range.endPosition,
    },
  );

  // TODO: `doc` is not needed for this!
  PositionOrRange inverseMapPosition(
    Position positionAfterEdit,
    AbstractText doc,
  ) => inverse(doc).mapPosition(positionAfterEdit);

  Range inverseMapRange(Range range, AbstractText doc) =>
      inverse(doc).mapRange(range);

  String apply(AbstractText text) {
    final result = StringBuffer();
    var lastEditEnd = const Position(1, 1);
    for (final replacement in replacements) {
      final r = _rangeFromPositions(
        lastEditEnd,
        replacement.range.startPosition,
      );
      if (!r.isEmpty) {
        result.write(text.getValueOfRange(r));
      }
      result.write(replacement.text);
      lastEditEnd = replacement.range.endPosition;
    }
    final r = _rangeFromPositions(lastEditEnd, text.endPositionExclusive);
    if (!r.isEmpty) {
      result.write(text.getValueOfRange(r));
    }
    return result.toString();
  }

  String applyToString(String str) => apply(StringText(str));

  /// Creates an edit that reverts this edit of [doc].
  TextEdit inverse(AbstractText doc) {
    final ranges = newRanges;
    return TextEdit([
      for (final (idx, e) in replacements.indexed)
        TextReplacement(ranges[idx], doc.getValueOfRange(e.range)),
    ]);
  }

  /// The range of each new text after the edit.
  List<Range> get newRanges {
    final newRanges = <Range>[];
    var previousEditEndLineNumber = 0;
    var lineOffset = 0;
    var columnOffset = 0;
    for (final replacement in replacements) {
      final textLength = TextLength.ofText(replacement.text);
      final newRangeStart = Position(
        replacement.range.startLineNumber + lineOffset,
        replacement.range.startColumn +
            (replacement.range.startLineNumber == previousEditEndLineNumber
                ? columnOffset
                : 0),
      );
      final newRange = textLength.createRange(newRangeStart);
      newRanges.add(newRange);
      lineOffset = newRange.endLineNumber - replacement.range.endLineNumber;
      columnOffset = newRange.endColumn - replacement.range.endColumn;
      previousEditEndLineNumber = replacement.range.endLineNumber;
    }
    return newRanges;
  }

  /// One replacement with the same effect on [text]. There must be one
  /// replacement at least.
  TextReplacement toReplacement(AbstractText text) =>
      TextReplacement.joinReplacements(replacements, text);

  @override
  bool operator ==(Object other) =>
      other is TextEdit &&
      const ListEquality<TextReplacement>().equals(
        replacements,
        other.replacements,
      );

  @override
  int get hashCode => Object.hashAll(replacements);

  /// Combines two edits into one with the same effect.
  /// WARNING: Upstream says about this: "This is written by AI, but well
  /// tested. I do not understand the implementation myself."
  ///
  /// It walks over the text between the two edits (s1), whose pieces come from
  /// the original text (s0) or from this edit. The head is the piece at the
  /// current position.
  ///
  /// Invariant:
  /// ```txt
  /// other.applyToString(edit.applyToString(s0)) == edit.compose(other).applyToString(s0)
  /// ```
  TextEdit compose(TextEdit other) {
    final edits1 = normalize();
    final edits2 = other.normalize();

    if (edits1.replacements.isEmpty) {
      return edits2;
    }
    if (edits2.replacements.isEmpty) {
      return edits1;
    }

    final resultReplacements = <TextReplacement>[];

    var edit1Idx = 0;
    var lastEdit1EndInS0 = const Position(1, 1);

    // The range of the head in s0. Its text is null when it is unchanged.
    var headSrcStart = const Position(1, 1);
    var headSrcEnd = const Position(1, 1);
    String? headText;
    var headLength = TextLength.zero;

    var headHasValue = false;
    // After the last replacement of this edit
    var headIsInfinite = false;

    var currentPosInS1 = const Position(1, 1);

    void ensureHead() {
      if (headHasValue) {
        return;
      }

      if (edit1Idx < edits1.replacements.length) {
        final nextEdit = edits1.replacements[edit1Idx];
        final nextEditStart = nextEdit.range.startPosition;

        final gapIsEmpty = lastEdit1EndInS0 == nextEditStart;

        if (!gapIsEmpty) {
          headSrcStart = lastEdit1EndInS0;
          headSrcEnd = nextEditStart;
          headText = null;
          headLength = TextLength.betweenPositions(
            lastEdit1EndInS0,
            nextEditStart,
          );
          lastEdit1EndInS0 = nextEditStart;
        } else {
          headSrcStart = nextEditStart;
          headSrcEnd = nextEdit.range.endPosition;
          headText = nextEdit.text;
          headLength = TextLength.ofText(nextEdit.text);
          lastEdit1EndInS0 = headSrcEnd;
          edit1Idx++;
        }
      } else {
        headIsInfinite = true;
        headSrcStart = lastEdit1EndInS0;
      }
      headHasValue = true;
    }

    void addHead(String text) => resultReplacements.add(
      TextReplacement(Range.fromPositions(headSrcStart, headSrcEnd), text),
    );

    for (final r2 in edits2.replacements) {
      final r2Start = r2.range.startPosition;
      final r2End = r2.range.endPosition;

      // Copy over the changes of this edit before r2.
      while (currentPosInS1 != r2Start) {
        ensureHead();

        final splitLength = TextLength.betweenPositions(
          currentPosInS1,
          r2Start,
        );
        if (headIsInfinite) {
          currentPosInS1 = r2Start;
          headSrcStart = splitLength.addToPosition(headSrcStart);
          break;
        }

        final headEndInS1 = headLength.addToPosition(currentPosInS1);

        if (r2Start.isBefore(headEndInS1)) {
          if (headText case final text?) {
            final (t1, t2) = _splitText(text, splitLength);
            addHead(t1);
            headText = t2;
            headSrcStart = headSrcEnd;
          } else {
            headSrcStart = splitLength.addToPosition(headSrcStart);
          }
          headLength = splitLength.lengthDiffNonNegative(headLength);
          currentPosInS1 = r2Start;
          break;
        }

        if (headText case final text?) {
          addHead(text);
        }

        currentPosInS1 = headEndInS1;
        headHasValue = false;
      }

      // Take away what r2 replaces.
      Position? consumedStartInS0;
      Position? consumedEndInS0;

      while (currentPosInS1 != r2End) {
        ensureHead();
        consumedStartInS0 ??= headSrcStart;

        final splitLength = TextLength.betweenPositions(currentPosInS1, r2End);
        if (headIsInfinite) {
          headSrcStart = splitLength.addToPosition(headSrcStart);
          consumedEndInS0 = headSrcStart;
          currentPosInS1 = r2End;
          break;
        }

        final headEndInS1 = headLength.addToPosition(currentPosInS1);

        if (r2End.isBefore(headEndInS1)) {
          if (headText case final text?) {
            headText = _splitText(text, splitLength).$2;
            headSrcStart = headSrcEnd;
          } else {
            headSrcStart = splitLength.addToPosition(headSrcStart);
          }
          consumedEndInS0 = headSrcStart;
          headLength = splitLength.lengthDiffNonNegative(headLength);
          currentPosInS1 = r2End;
          break;
        }

        consumedEndInS0 = headSrcEnd;

        currentPosInS1 = headEndInS1;
        headHasValue = false;
      }

      if (consumedStartInS0 == null) {
        ensureHead();
      }
      resultReplacements.add(
        TextReplacement(
          Range.fromPositions(
            consumedStartInS0 ?? headSrcStart,
            consumedEndInS0 ?? headSrcStart,
          ),
          r2.text,
        ),
      );
    }

    while (true) {
      ensureHead();
      if (headIsInfinite) {
        break;
      }
      if (headText case final text?) {
        addHead(text);
      }
      headHasValue = false;
    }

    return TextEdit(resultReplacements).normalize();
  }

  static (String, String) _splitText(String text, TextLength length) {
    var offset = 0;
    for (var line = 0; line < length.lineCount; line++) {
      final idx = text.indexOf('\n', offset);
      if (idx == -1) {
        throw BugIndicatingError('Text length mismatch');
      }
      offset = idx + 1;
    }
    offset = math.min(offset + length.columnCount, text.length);
    return (text.substring(0, offset), text.substring(offset));
  }

  @override
  String toString() => replacements.join('\n');

  /// Shows each replacement with some of the text around it.
  ///
  /// Upstream's `toString` does this when it gets a text.
  String toStringOn(AbstractText text) {
    const maxLength = 10;

    String shorten(String value) => value.length <= maxLength
        ? value
        : '${value.substring(0, maxLength ~/ 2)}...'
              '${value.substring(value.length - maxLength ~/ 2)}';

    return replacements
        .map((r) {
          // Get text before the edit
          final beforeRange = Range.fromPositions(
            Position(math.max(1, r.range.startLineNumber - 1), 1),
            r.range.startPosition,
          );
          var beforeText = text.getValueOfRange(beforeRange);
          if (beforeText.length > maxLength) {
            beforeText =
                '...${beforeText.substring(beforeText.length - maxLength)}';
          }

          // Get text after the edit
          final afterRange = Range.fromPositions(
            r.range.endPosition,
            Position(r.range.endLineNumber + 1, 1),
          );
          var afterText = text.getValueOfRange(afterRange);
          if (afterText.length > maxLength) {
            afterText = '${afterText.substring(0, maxLength)}...';
          }

          final replacedText = shorten(text.getValueOfRange(r.range));
          final newText = shorten(r.text);

          return replacedText.isEmpty
              ? '$beforeText❰$newText❱$afterText'
              : '$beforeText❰$replacedText↦$newText❱$afterText';
        })
        .join('\n');
  }
}

/// The replacement of a range by a text.
@immutable
class const TextReplacement(final Range range, final String text) {
  /// One replacement with the effect of all [replacements] on [initialValue].
  /// There must be one replacement at least.
  factory joinReplacements(
    List<TextReplacement> replacements,
    AbstractText initialValue,
  ) {
    if (replacements.isEmpty) {
      throw BugIndicatingError();
    }
    if (replacements.length == 1) {
      return replacements.first;
    }

    final newText = StringBuffer();
    TextReplacement? previous;
    for (final curEdit in replacements) {
      if (previous != null) {
        final gapRange = Range.fromPositions(
          previous.range.endPosition,
          curEdit.range.startPosition,
        );
        newText.write(initialValue.getValueOfRange(gapRange));
      }
      newText.write(curEdit.text);
      previous = curEdit;
    }
    return TextReplacement(
      Range.fromPositions(
        replacements.first.range.startPosition,
        replacements.last.range.endPosition,
      ),
      newText.toString(),
    );
  }

  /// Takes any kind of string replacement.
  new fromStringReplacement(
    BaseStringReplacement<dynamic> replacement,
    AbstractText initialState,
  ) : this(
        initialState.transformer.getRange(replacement.replaceRange),
        replacement.newText,
      );

  new delete(Range range) : this(range, '');

  bool get isEmpty => range.isEmpty && text.isEmpty;

  SingleEditOperation toSingleEditOperation() =>
      SingleEditOperation(range: range, text: text);

  TextEdit toEdit() => TextEdit([this]);

  /// Compares only the ends of the ranges, so that a selection is equal to its
  /// range here.
  @override
  bool operator ==(Object other) =>
      other is TextReplacement &&
      range.equalsRange(other.range) &&
      text == other.text;

  @override
  int get hashCode => Object.hash(
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
    text,
  );

  /// Adds the text of [initialValue] around this range, up to [range].
  TextReplacement extendToCoverRange(Range range, AbstractText initialValue) {
    if (this.range.containsRange(range)) {
      return this;
    }

    final newRange = this.range.plusRange(range);
    final textBefore = initialValue.getValueOfRange(
      Range.fromPositions(newRange.startPosition, this.range.startPosition),
    );
    final textAfter = initialValue.getValueOfRange(
      Range.fromPositions(this.range.endPosition, newRange.endPosition),
    );
    return TextReplacement(newRange, textBefore + text + textAfter);
  }

  TextReplacement extendToFullLine(AbstractText initialValue) {
    final newRange = Range(
      range.startLineNumber,
      1,
      range.endLineNumber,
      initialValue.transformer.getLineLength(range.endLineNumber) + 1,
    );
    return extendToCoverRange(newRange, initialValue);
  }

  TextReplacement removeCommonPrefixAndSuffix(AbstractText text) =>
      removeCommonPrefix(text).removeCommonSuffix(text);

  TextReplacement removeCommonPrefix(AbstractText text) {
    final normalizedOriginalText = _withLf(text.getValueOfRange(range));
    final normalizedModifiedText = _withLf(this.text);

    final commonPrefixLen = commonPrefixLength(
      normalizedOriginalText,
      normalizedModifiedText,
    );
    final start = TextLength.ofText(
      normalizedOriginalText.substring(0, commonPrefixLen),
    ).addToPosition(range.startPosition);

    return TextReplacement(
      Range.fromPositions(start, range.endPosition),
      normalizedModifiedText.substring(commonPrefixLen),
    );
  }

  TextReplacement removeCommonSuffix(AbstractText text) {
    final normalizedOriginalText = _withLf(text.getValueOfRange(range));
    final normalizedModifiedText = _withLf(this.text);

    final commonSuffixLen = commonSuffixLength(
      normalizedOriginalText,
      normalizedModifiedText,
    );
    final end = TextLength.ofText(
      normalizedOriginalText.substring(
        0,
        normalizedOriginalText.length - commonSuffixLen,
      ),
    ).addToPosition(range.startPosition);

    return TextReplacement(
      Range.fromPositions(range.startPosition, end),
      normalizedModifiedText.substring(
        0,
        normalizedModifiedText.length - commonSuffixLen,
      ),
    );
  }

  /// Whether this only takes something away from [text].
  bool isEffectiveDeletion(AbstractText text) {
    var newText = _withLf(this.text);
    var existingText = _withLf(text.getValueOfRange(range));
    final l = commonPrefixLength(newText, existingText);
    newText = newText.substring(l);
    existingText = existingText.substring(l);

    return commonSuffixLength(newText, existingText) == newText.length;
  }

  @override
  String toString() {
    final start = range.startPosition;
    final end = range.endPosition;
    return '(${start.lineNumber},${start.column} -> '
        '${end.lineNumber},${end.column}): "$text"';
  }
}

String _withLf(String text) => text.replaceAll('\r\n', '\n');

Range _rangeFromPositions(Position start, Position end) {
  if (start.lineNumber == end.lineNumber && start.column == kMaxSafeInteger) {
    return Range.fromPositions(end);
  } else if (!start.isBeforeOrEqual(end)) {
    throw BugIndicatingError('start must be before end');
  }
  return Range.fromPositions(start, end);
}
