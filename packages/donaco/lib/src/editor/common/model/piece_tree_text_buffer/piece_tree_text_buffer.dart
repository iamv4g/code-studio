import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../../base/common/strings.dart' as strings;
import '../../core/misc/eol_counter.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../core/text_change.dart';
import '../../model.dart';
import 'piece_tree_base.dart';

final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

/// An edit that is ready to be made in a [PieceTreeTextBuffer].
class ValidatedEditOperation({
  /// The place among the edits that were given.
  required final int sortIndex,
  required final SingleEditOperationIdentifier? identifier,
  required final Range range,
  required final int rangeOffset,
  required final int rangeLength,

  /// The new text, with the line endings of the buffer.
  required final String text,
  required final bool forceMoveMarkers,
  required final bool isAutoWhitespaceEdit,

  /// The [countEol] of [text], if it is known already.
  final EolCount? _lines,
}) {
  /// The line endings of [text], counted once for all that need them.
  late final EolCount lines = _lines ?? countEol(text);
  int get eolCount => lines.eolCount;
  int get firstLineLength => lines.firstLineLength;
  int get lastLineLength => lines.lastLineLength;
}

/// A text in a [PieceTreeBase], which several edits can change at once.
class PieceTreeTextBuffer implements ITextBuffer {
  new(
    this._pieceTree, {
    required this.bom,
    required bool containsRtl,
    required bool containsUnusualLineTerminators,
    required bool isBasicAscii,
  }) : _mightContainRtl = containsRtl,
       _mightContainUnusualLineTerminators = containsUnusualLineTerminators,
       _mightContainNonBasicAscii = !isBasicAscii;

  final PieceTreeBase _pieceTree;

  @visibleForTesting
  PieceTreeBase get pieceTree => _pieceTree;

  // #region TextBuffer

  @override
  bool equals(ITextBuffer other) =>
      other is PieceTreeTextBuffer &&
      bom == other.bom &&
      eol == other.eol &&
      _pieceTree.hasSameTextAs(other._pieceTree);

  @override
  bool get mightContainRtl => _mightContainRtl;
  bool _mightContainRtl;

  @override
  bool get mightContainUnusualLineTerminators =>
      _mightContainUnusualLineTerminators;
  bool _mightContainUnusualLineTerminators;

  @override
  void resetMightContainUnusualLineTerminators() =>
      _mightContainUnusualLineTerminators = false;

  @override
  bool get mightContainNonBasicAscii => _mightContainNonBasicAscii;
  bool _mightContainNonBasicAscii;

  @override
  final String bom;

  @override
  String get eol => _pieceTree.eol;

  @override
  ITextSnapshot createSnapshot({required bool preserveBom}) =>
      _pieceTree.createSnapshot(preserveBom ? bom : '');

  @override
  int getOffsetAt(int lineNumber, int column) =>
      _pieceTree.getOffsetAt(lineNumber, column);

  @override
  Position getPositionAt(int offset) => _pieceTree.getPositionAt(offset);

  @override
  Range getRangeAt(int offset, int length) => Range.fromPositions(
    getPositionAt(offset),
    getPositionAt(offset + length),
  );

  @override
  String getValueInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) => _pieceTree.getValueInRange(range, _endOfLine(eol));

  @override
  int getValueLengthInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) {
    if (range.startLineNumber == range.endLineNumber) {
      return range.endColumn - range.startColumn;
    }

    final startOffset = getOffsetAt(range.startLineNumber, range.startColumn);
    final endOffset = getOffsetAt(range.endLineNumber, range.endColumn);

    // offsets use the text EOL, so we need to compensate for length differences
    // if the requested EOL doesn't match the text EOL
    final delta = _endOfLine(eol).length - this.eol.length;
    final eolCount = range.endLineNumber - range.startLineNumber;
    return endOffset - startOffset + delta * eolCount;
  }

  @override
  int getCharacterCountInRange(
    Range range, [
    EndOfLinePreference eol = .textDefined,
  ]) {
    if (!_mightContainNonBasicAscii) {
      return getValueLengthInRange(range, eol);
    }

    // we must count by iterating
    final Range(:startLineNumber, :endLineNumber) = range;
    var result = _endOfLine(eol).length * (endLineNumber - startLineNumber);
    for (var line = startLineNumber; line <= endLineNumber; line++) {
      final content = getLineContent(line);
      final end = line == endLineNumber ? range.endColumn - 1 : content.length;
      for (
        var offset = line == startLineNumber ? range.startColumn - 1 : 0;
        offset < end;
        offset++
      ) {
        result++;
        if (strings.isHighSurrogate(content.codeUnitAt(offset))) {
          offset++;
        }
      }
    }
    return result;
  }

  @override
  String getNearestChunk(int offset) => _pieceTree.getNearestChunk(offset);

  @override
  int get length => _pieceTree.length;

  @override
  int get lineCount => _pieceTree.lineCount;

  @override
  List<String> getLinesContent() => _pieceTree.getLinesContent();

  @override
  String getLineContent(int lineNumber) =>
      _pieceTree.getLineContent(lineNumber);

  @override
  int getLineCharCode(int lineNumber, int index) =>
      _pieceTree.getLineCharCode(lineNumber, index);

  @override
  int getCharCode(int offset) => _pieceTree.getCharCode(offset);

  @override
  int getLineLength(int lineNumber) => _pieceTree.getLineLength(lineNumber);

  @override
  int validateColumn(int lineNumber, int column) =>
      _pieceTree.validateColumn(lineNumber, column);

  @override
  int getLineMinColumn(int lineNumber) => 1;

  @override
  int getLineMaxColumn(int lineNumber) => getLineLength(lineNumber) + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      strings.firstNonWhitespaceIndex(getLineContent(lineNumber)) + 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) {
    final index = strings.lastNonWhitespaceIndex(getLineContent(lineNumber));
    return index == -1 ? 0 : index + 2;
  }

  String _endOfLine(EndOfLinePreference preference) => switch (preference) {
    .lf => '\n',
    .crlf => '\r\n',
    .textDefined => eol,
  };

  @override
  void setEol(String newEol) => _pieceTree.setEol(newEol);

  @override
  ApplyEditsResult applyEdits(
    List<ValidAnnotatedEditOperation> rawOperations, {
    required bool recordTrimAutoWhitespace,
    required bool computeUndoEdits,
  }) {
    var mightContainRtl = _mightContainRtl;
    var mightContainUnusualLineTerminators =
        _mightContainUnusualLineTerminators;
    var mightContainNonBasicAscii = _mightContainNonBasicAscii;
    for (final ValidAnnotatedEditOperation(:text) in rawOperations) {
      // Text of basic ASCII has nothing of what the others look for.
      if (text == null || strings.isBasicAscii(text)) {
        continue;
      }
      mightContainNonBasicAscii = true;
      mightContainRtl = mightContainRtl || strings.containsRtl(text);
      mightContainUnusualLineTerminators =
          mightContainUnusualLineTerminators ||
          strings.containsUnusualLineTerminators(text);
    }

    var operations = [
      for (var i = 0; i < rawOperations.length; i++)
        _validate(rawOperations[i], i),
    ];
    if (operations.length > 1) {
      operations = _sorted(operations);
    }
    final hasTouchingRanges = _checkRanges(operations);
    if (!rawOperations.any((operation) => operation.isTracked)) {
      operations = _reduceOperations(operations);
    }

    // Delta encode operations
    final reverseRanges = computeUndoEdits || recordTrimAutoWhitespace
        ? getInverseEditRanges(operations)
        : const <Range>[];
    final trimCandidates = recordTrimAutoWhitespace
        ? _trimAutoWhitespaceCandidates(operations, reverseRanges)
        : const <_TrimCandidate>[];

    List<ValidEditOperation>? reverseEdits;
    if (computeUndoEdits) {
      reverseEdits = _reverseEdits(
        operations,
        reverseRanges,
        // Can only sort reverse operations when the order is not significant
        inGivenOrder: !hasTouchingRanges,
      );
    }

    _mightContainRtl = mightContainRtl;
    _mightContainUnusualLineTerminators = mightContainUnusualLineTerminators;
    _mightContainNonBasicAscii = mightContainNonBasicAscii;

    final changes = _doApplyEdits(operations);
    return ApplyEditsResult(
      reverseEdits: reverseEdits,
      changes: changes,
      trimAutoWhitespaceLineNumbers: trimCandidates.isEmpty
          ? null
          : _linesToTrim(trimCandidates),
    );
  }

  ValidatedEditOperation _validate(
    ValidAnnotatedEditOperation operation,
    int sortIndex,
  ) {
    final range = operation.range;
    var text = operation.text ?? '';
    EolCount? lines = countEol(text);
    final textEol = lines.eol;
    final expectedEol = eol == '\r\n' ? StringEol.crlf : StringEol.lf;
    if (textEol != .unknown && textEol != expectedEol) {
      text = text.replaceAll(_lineEnding, eol);
      lines = null;
    }
    return ValidatedEditOperation(
      sortIndex: sortIndex,
      identifier: operation.identifier,
      range: range,
      rangeOffset: getOffsetAt(range.startLineNumber, range.startColumn),
      rangeLength: getValueLengthInRange(range),
      text: text,
      lines: lines,
      forceMoveMarkers: operation.forceMoveMarkers,
      isAutoWhitespaceEdit: operation.isAutoWhitespaceEdit,
    );
  }

  /// Returns whether two ranges of the sorted [operations] touch.
  static bool _checkRanges(List<ValidatedEditOperation> operations) {
    var hasTouchingRanges = false;
    for (var i = 0; i < operations.length - 1; i++) {
      final rangeEnd = operations[i].range.endPosition;
      final nextRangeStart = operations[i + 1].range.startPosition;
      if (nextRangeStart.isBefore(rangeEnd)) {
        throw ArgumentError('Overlapping ranges are not allowed!');
      }
      hasTouchingRanges = hasTouchingRanges || nextRangeStart == rangeEnd;
    }
    return hasTouchingRanges;
  }

  /// The lines that will only have the whitespace that [operations] insert
  /// automatically, and what they have now.
  List<_TrimCandidate> _trimAutoWhitespaceCandidates(
    List<ValidatedEditOperation> operations,
    List<Range> reverseRanges,
  ) {
    final candidates = <_TrimCandidate>[];
    for (var i = 0; i < operations.length; i++) {
      final operation = operations[i];
      if (!operation.isAutoWhitespaceEdit || !operation.range.isEmpty) {
        continue;
      }
      final Range(:startLineNumber, :endLineNumber) = reverseRanges[i];
      final firstLine = getLineContent(operation.range.startLineNumber);
      if (strings.firstNonWhitespaceIndex(firstLine) == -1) {
        candidates.add((lineNumber: startLineNumber, oldContent: firstLine));
      }
      for (var line = startLineNumber + 1; line <= endLineNumber; line++) {
        candidates.add((lineNumber: line, oldContent: ''));
      }
    }
    return candidates;
  }

  /// Returns the lines of [candidates] that have got only whitespace, the last
  /// one first.
  List<int> _linesToTrim(List<_TrimCandidate> candidates) {
    // The first candidate of a line counts, so that their order must stay.
    mergeSort(candidates, compare: (a, b) => b.lineNumber - a.lineNumber);

    final lineNumbers = <int>[];
    int? previousLineNumber;
    for (final (:lineNumber, :oldContent) in candidates) {
      if (lineNumber == previousLineNumber) {
        // Do not have the same line number twice
        continue;
      }
      previousLineNumber = lineNumber;

      final content = getLineContent(lineNumber);
      if (content.isNotEmpty &&
          content != oldContent &&
          strings.firstNonWhitespaceIndex(content) == -1) {
        lineNumbers.add(lineNumber);
      }
    }
    return lineNumbers;
  }

  List<ValidEditOperation> _reverseEdits(
    List<ValidatedEditOperation> operations,
    List<Range> reverseRanges, {
    required bool inGivenOrder,
  }) {
    var deltaOffset = 0;
    final edits = <ValidEditOperation>[];
    for (var i = 0; i < operations.length; i++) {
      final operation = operations[i];
      final oldText = getValueInRange(operation.range);
      edits.add(
        ValidEditOperation(
          identifier: operation.identifier,
          range: reverseRanges[i],
          text: oldText,
          textChange: TextChange(
            operation.rangeOffset,
            oldText,
            operation.rangeOffset + deltaOffset,
            operation.text,
          ),
        ),
      );
      deltaOffset += operation.text.length - oldText.length;
    }
    if (!inGivenOrder || operations.length == 1) {
      return edits;
    }
    // The sort indexes are the places in the given order.
    final result = [...edits];
    for (var i = 0; i < operations.length; i++) {
      result[operations[i].sortIndex] = edits[i];
    }
    return result;
  }

  /// Transform operations such that they represent the same logic edit,
  /// but that they also do not cause OOM crashes.
  List<ValidatedEditOperation> _reduceOperations(
    List<ValidatedEditOperation> operations,
  ) {
    if (operations.length < 1000) {
      // We know from empirical testing that a thousand edits work fine
      // regardless of their shape.
      return operations;
    }

    // At one point, due to how events are emitted and how each operation is
    // handled, some operations can trigger a high amount of temporary string
    // allocations, that will immediately get edited again.
    // e.g. a formatter inserting ridiculous ammounts of \n on a model with a
    // single line
    // Therefore, the strategy is to collapse all the operations into a huge
    // single edit operation
    return [toSingleEditOperation(operations)];
  }

  @visibleForTesting
  ValidatedEditOperation toSingleEditOperation(
    List<ValidatedEditOperation> operations,
  ) {
    final range = Range.fromPositions(
      operations.first.range.startPosition,
      operations.last.range.endPosition,
    );
    var lastEnd = range.startPosition;
    final text = StringBuffer();
    for (final operation in operations) {
      text
        // (1) -- Push old text
        ..write(
          getValueInRange(
            Range.fromPositions(lastEnd, operation.range.startPosition),
          ),
        )
        // (2) -- Push new text
        ..write(operation.text);
      lastEnd = operation.range.endPosition;
    }

    return ValidatedEditOperation(
      sortIndex: 0,
      identifier: operations.first.identifier,
      range: range,
      rangeOffset: getOffsetAt(range.startLineNumber, range.startColumn),
      rangeLength: getValueLengthInRange(range),
      text: text.toString(),
      forceMoveMarkers: operations.any(
        (operation) => operation.forceMoveMarkers,
      ),
      isAutoWhitespaceEdit: false,
    );
  }

  /// Makes the sorted [operations] from bottom to top.
  List<InternalModelContentChange> _doApplyEdits(
    List<ValidatedEditOperation> operations,
  ) {
    final contentChanges = <InternalModelContentChange>[];
    for (var i = operations.length - 1; i >= 0; i--) {
      final operation = operations[i];
      final ValidatedEditOperation(:range, :rangeOffset, :rangeLength, :text) =
          operation;
      if (range.isEmpty && text.isEmpty) {
        // no-op
        continue;
      }

      _pieceTree.delete(rangeOffset, rangeLength);
      if (text.isNotEmpty) {
        _pieceTree.insert(rangeOffset, text, eolNormalized: true);
      }

      contentChanges.add(
        InternalModelContentChange(
          // The range may be a Selection.
          range: Range.fromPositions(range.startPosition, range.endPosition),
          rangeOffset: rangeOffset,
          rangeLength: rangeLength,
          text: text,
          lines: operation.lines,
          forceMoveMarkers: operation.forceMoveMarkers,
        ),
      );
    }
    return contentChanges;
  }

  @override
  List<FindMatch> findMatchesLineByLine(
    Range searchRange,
    SearchData searchData, {
    required bool captureMatches,
    required int limitResultCount,
  }) => _pieceTree.findMatchesLineByLine(
    searchRange,
    searchData,
    captureMatches: captureMatches,
    limitResultCount: limitResultCount,
  );

  // #endregion

  // #region helper

  /// Returns the range that each new text will have.
  ///
  /// Assumes [operations] are validated and sorted ascending
  @visibleForTesting
  static List<Range> getInverseEditRanges(
    List<ValidatedEditOperation> operations,
  ) {
    final result = <Range>[];
    var previousEnd = const Position(1, 1);
    var previousNewEnd = previousEnd;
    for (final operation in operations) {
      final Position(:lineNumber, :column) = operation.range.startPosition;
      final start = Position(
        previousNewEnd.lineNumber + lineNumber - previousEnd.lineNumber,
        lineNumber == previousEnd.lineNumber
            ? previousNewEnd.column + column - previousEnd.column
            : column,
      );
      final end = operation.eolCount == 0
          ? Position(start.lineNumber, start.column + operation.firstLineLength)
          : Position(
              start.lineNumber + operation.eolCount,
              operation.lastLineLength + 1,
            );
      result.add(Range.fromPositions(start, end));
      previousEnd = operation.range.endPosition;
      previousNewEnd = end;
    }
    return result;
  }

  /// [operations] in the order of the text. Most come in that order already, or in
  /// the opposite one, which [List.sort] does not notice.
  static List<ValidatedEditOperation> _sorted(
    List<ValidatedEditOperation> operations,
  ) {
    if (operations.isSorted(_compareAscending)) {
      return operations;
    }
    final reversed = operations.reversed.toList();
    return reversed.isSorted(_compareAscending)
        ? reversed
        : (operations..sort(_compareAscending));
  }

  /// Never gives 0, because no two edits have the same `sortIndex`.
  static int _compareAscending(
    ValidatedEditOperation a,
    ValidatedEditOperation b,
  ) {
    final result = Range.compareRangesUsingEnds(a.range, b.range);
    return result == 0 ? a.sortIndex - b.sortIndex : result;
  }

  // #endregion
}

typedef _TrimCandidate = ({int lineNumber, String oldContent});
