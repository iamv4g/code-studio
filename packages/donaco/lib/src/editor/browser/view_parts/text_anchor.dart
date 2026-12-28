import '../../common/core/misc/eol_counter.dart';
import '../../common/core/position.dart';
import '../../common/core/range.dart';
import '../../common/model.dart';
import '../../common/model/mirror_text_model.dart';

/// The column of the end of a line that is not known yet, behind everything that a
/// line can have.
const _kUnknownEnd = 0x3fffffff;

/// A place in the text that follows it, for something that the editor shows there.
///
/// Behind the end of a line it stays with that end, and behind a column with what
/// stands in front of it. In a part of the text that is replaced it keeps the number
/// of its line, but does not leave what was put there.
///
/// One for a whole line stands at its start. It goes with the text of that line when the
/// line is put behind another one, and is parted from it again.
class TextAnchor(
  int lineNumber,

  /// Null is behind the whole line.
  int? column, {
  final bool _isForLine = false,
}) {
  new forLine(int lineNumber) : this(lineNumber, 1, isForLine: true);

  int _lineNumber = lineNumber;
  int _column = column ?? _kUnknownEnd;
  bool _isBehindLine = column == null;

  int get lineNumber => _lineNumber;
  int? get column => _isBehindLine ? null : _column;

  void moveTo(int lineNumber, int? column) {
    _lineNumber = lineNumber;
    _column = column ?? _kUnknownEnd;
    _isBehindLine = column == null;
  }

  /// Has to be called when the line can have another end that is not known yet.
  void forgetEnd() {
    if (_isBehindLine) {
      _column = _kUnknownEnd;
    }
  }

  /// Where it is in [text], which it is counted from the next time.
  Position validateIn(ITextModel text) {
    final position = text.validatePosition(Position(_lineNumber, _column));
    _lineNumber = position.lineNumber;
    _column = position.column;
    return position;
  }

  /// Follows the text through [change], which is not above its line.
  /// [linesAbove] come with the changes above it, which are in [text] already.
  void _follow(ModelContentChange change, int linesAbove, ITextModel text) {
    final Range(startPosition: start, endPosition: end, :isEmpty) =
        change.range;
    final line = _lineNumber;
    final place = Position(line, _column);
    final EolCount(:eolCount, :firstLineLength, :lastLineLength) = change.lines;
    final isParted = _isForLine && _column > 1 && isEmpty;
    if (place.isBefore(start) ||
        place == start && !_isBehindLine && !isParted) {
      // Nothing in front of it has changed.
      return;
    }
    if (isEmpty && place == start && !isParted) {
      _column += firstLineLength;
    } else if (place.isBefore(end)) {
      var newEnd = Position(
        start.lineNumber + eolCount,
        lastLineLength + (eolCount == 0 ? start.column : 1),
      );
      if (!_isForLine &&
          newEnd.column == 1 &&
          newEnd.lineNumber > 1 &&
          end.lineNumber > start.lineNumber &&
          (eolCount > 0 ||
              text.getLineLength(newEnd.lineNumber + linesAbove) > 0)) {
        // That line has only text that was behind the change. An empty line that is
        // left where lines are deleted can be the own one: it is after an undo.
        newEnd = Position(newEnd.lineNumber - 1, _kUnknownEnd);
      }
      if (!place.isBefore(newEnd)) {
        _lineNumber = newEnd.lineNumber;
        _column = newEnd.column;
      }
      forgetEnd();
    } else {
      _lineNumber += eolCount - (end.lineNumber - start.lineNumber);
      if (line == end.lineNumber) {
        _column += lastLineLength - (end.column - 1);
        if (eolCount == 0) {
          _column += start.column - 1;
        }
      }
    }
  }
}

/// The changes of one edit, as anchors follow them. They go from the end of the text
/// to its start, and all are in [_text] already.
class TextAnchorChanges._(
  final List<ModelContentChange> _changes,
  final ITextModel _text,
) {
  new(List<ModelContentChange> changes, ITextModel text)
    : this._(_join(changes, text.eol), text);

  /// How many lines come with each change and those after it in the list, and 0 at
  /// the end.
  final List<int> _newLines = _countNewLines(_changes);

  /// The line in which the uppermost change begins, or one behind everything.
  final int _firstLine =
      _changes.lastOrNull?.range.startLineNumber ?? _kUnknownEnd;

  /// The line in which the lowest change ends.
  final int _lastLine = _changes.firstOrNull?.range.endLineNumber ?? 0;

  /// Makes one change of a deletion and what is put or deleted right in front of it.
  /// Alone the deletion would not tell on which side of the other an anchor is.
  static List<ModelContentChange> _join(
    List<ModelContentChange> changes,
    String eol,
  ) {
    if (changes.length < 2) {
      return changes;
    }
    final result = [changes.first];
    for (final above in changes.skip(1)) {
      final joined = _joinToDeletion(above, result.last, eol);
      if (joined == null) {
        result.add(above);
      } else {
        result.last = joined;
      }
    }
    return result;
  }

  static ModelContentChange? _joinToDeletion(
    ModelContentChange above,
    ModelContentChange below,
    String eol,
  ) {
    if (below.text.isNotEmpty) {
      return null;
    }
    final Range(startPosition: start, endPosition: end) = below.range;
    final between = below.rangeOffset - above.rangeOffset - above.rangeLength;
    if (between == 0 && (above.range.isEmpty || above.text.isEmpty)) {
      return ModelContentChange(
        range: Range.fromPositions(above.range.startPosition, end),
        rangeOffset: above.rangeOffset,
        rangeLength: above.rangeLength + below.rangeLength,
        text: above.text,
      );
    }
    if (between == eol.length &&
        start.column == 1 &&
        end.lineNumber > start.lineNumber &&
        above.range.isEmpty &&
        above.text.startsWith(eol)) {
      // New lines behind the end of a line are the same as new ones in front of the
      // next, which is replaced by them here.
      return ModelContentChange(
        range: below.range,
        rangeOffset: below.rangeOffset,
        rangeLength: below.rangeLength,
        text: above.text.substring(eol.length) + eol,
      );
    }
    return null;
  }

  static List<int> _countNewLines(List<ModelContentChange> changes) {
    final result = List.filled(changes.length + 1, 0);
    var sum = 0;
    for (var i = changes.length - 1; i >= 0; i--) {
      final ModelContentChange(:range, :lines) = changes[i];
      sum += lines.eolCount - (range.endLineNumber - range.startLineNumber);
      result[i] = sum;
    }
    return result;
  }

  /// Moves [anchor] with the text. Returns whether a change was at its line or began
  /// in the one behind it, and not only lines above it have come or gone.
  bool move(TextAnchor anchor) {
    final line = anchor._lineNumber;
    if (line + 1 < _firstLine) {
      return false;
    }
    if (line > _lastLine) {
      anchor._lineNumber += _newLines[0];
      return false;
    }
    var i = _findFirstUpTo(line + 1);
    if (_moveWithLinesAbove(anchor, i)) {
      return false;
    }
    do {
      anchor._follow(_changes[i], _newLines[++i], _text);
    } while (i < _changes.length && !_moveWithLinesAbove(anchor, i));
    return true;
  }

  /// Whether the change [i] and all that follow it are above the line of [anchor],
  /// which has moved with them then.
  bool _moveWithLinesAbove(TextAnchor anchor, int i) {
    if (_changes[i].range.endLineNumber >= anchor._lineNumber) {
      return false;
    }
    anchor._lineNumber += _newLines[i];
    return true;
  }

  /// The index of the first change that begins in [lineNumber] or above.
  int _findFirstUpTo(int lineNumber) {
    var low = 0;
    var high = _changes.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_changes[middle].range.startLineNumber > lineNumber) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}
