import '../../../core/text/text_length.dart';
import '../../mirror_text_model.dart';
import 'length.dart';

/// The replacement of a part of a text, without the new text.
class const TextEditInfo(
  final Length startOffset,
  final Length endOffset,
  final Length newLength,
) {
  new fromModelContentChange(ModelContentChange change)
    : this(
        .fromPosition(change.range.startPosition),
        .fromPosition(change.range.endPosition),
        Length(change.lines.eolCount, change.lines.lastLineLength),
      );

  /// Turns [changes], the last one in the text first, into edits in ascending
  /// order.
  static List<TextEditInfo> fromModelContentChanges(
    List<ModelContentChange> changes,
  ) => [for (final change in changes.reversed) .fromModelContentChange(change)];

  @override
  String toString() =>
      '[${startOffset.toTextLength()}...${endOffset.toTextLength()})'
      ' -> ${newLength.toTextLength()}';
}

/// Translates offsets after some edits to those before them.
///
/// The edits must be sorted by their offsets in ascending order. Each offset
/// that a method is called with must be equal to or greater than the last one.
class BeforeEditPositionMapper(List<TextEditInfo> edits) {
  final List<_TextEditInfoCache> _edits = [
    for (final edit in edits)
      (
        offset: edit.startOffset.toTextLength(),
        endOffsetBefore: edit.endOffset.toTextLength(),
        endOffsetAfter: edit.startOffset.add(edit.newLength).toTextLength(),
      ),
  ];

  int _nextEditIndex = 0;
  int _deltaOldToNewLineCount = 0;
  int _deltaOldToNewColumnCount = 0;

  /// The line in which the edits moved the columns, or null before the first
  /// one.
  int? _deltaLineInOld;

  Length getOffsetBeforeChange(Length offset) {
    _adjustNextEdit(offset);
    return _translateCurToOld(offset);
  }

  /// Returns null if there is no edit anymore.
  Length? getDistanceToNextChange(Length offset) {
    _adjustNextEdit(offset);
    return _nextEditIndex < _edits.length
        ? offset.lengthDiffNonNegative(
            _translateOldToCur(_edits[_nextEditIndex].offset),
          )
        : null;
  }

  Length _translateOldToCur(TextLength oldOffset) => Length(
    oldOffset.lineCount + _deltaOldToNewLineCount,
    oldOffset.lineCount == _deltaLineInOld
        ? oldOffset.columnCount + _deltaOldToNewColumnCount
        : oldOffset.columnCount,
  );

  Length _translateCurToOld(Length newOffset) {
    final oldLineCount = newOffset.lineCount - _deltaOldToNewLineCount;
    return Length(
      oldLineCount,
      oldLineCount == _deltaLineInOld
          ? newOffset.columnCount - _deltaOldToNewColumnCount
          : newOffset.columnCount,
    );
  }

  void _adjustNextEdit(Length offset) {
    while (_nextEditIndex < _edits.length) {
      final nextEdit = _edits[_nextEditIndex];

      // After applying the edit, what is its end offset (considering all
      // previous edits)?
      final endOffsetInCur = _translateOldToCur(nextEdit.endOffsetAfter);
      if (offset.isLessThan(endOffsetInCur)) {
        // We are in or before the edit.
        break;
      }

      // We are after the edit, skip it
      _nextEditIndex++;

      // Before applying the edit, what is its end offset (considering all
      // previous edits)?
      final endOffsetBeforeInCur = _translateOldToCur(nextEdit.endOffsetBefore);

      if (_deltaLineInOld != nextEdit.endOffsetBefore.lineCount) {
        _deltaLineInOld = nextEdit.endOffsetBefore.lineCount;
        _deltaOldToNewColumnCount = 0;
      }
      _deltaOldToNewLineCount +=
          endOffsetInCur.lineCount - endOffsetBeforeInCur.lineCount;
      _deltaOldToNewColumnCount +=
          endOffsetInCur.columnCount - endOffsetBeforeInCur.columnCount;
    }
  }
}

typedef _TextEditInfoCache = ({
  TextLength offset,
  TextLength endOffsetBefore,
  TextLength endOffsetAfter,
});
