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
  ///
  /// [hasLostLine] says that a change before it in the same edit has taken the end of
  /// its line away, so that it only parts what is left in front from what is left
  /// behind. Returns the same for the change after it, and [_findLine] has to follow
  /// the last one then.
  bool _follow(ModelContentChange change, {required bool hasLostLine}) {
    final Range(startPosition: start, endPosition: end, :isEmpty) =
        change.range;
    final line = _lineNumber;
    final place = Position(line, _column);
    final EolCount(:eolCount, :firstLineLength, :lastLineLength) = change.lines;
    final isParted = (hasLostLine || _isForLine && _column > 1) && isEmpty;
    if (place.isBefore(start) ||
        place == start && !_isBehindLine && !isParted) {
      // Nothing in front of it has changed.
      return hasLostLine;
    }
    if (isEmpty && place == start && !isParted) {
      _column += firstLineLength;
    } else if (place.isBefore(end)) {
      final newEnd = Position(
        start.lineNumber + eolCount,
        lastLineLength + (eolCount == 0 ? start.column : 1),
      );
      if (!place.isBefore(newEnd)) {
        _lineNumber = newEnd.lineNumber;
        _column = newEnd.column;
        if (!_isForLine && end.lineNumber > start.lineNumber) {
          return true;
        }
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
    return hasLostLine;
  }

  /// Takes a line of [text], in which all changes are, after the own one was lost.
  void _findLine(ITextModel text) {
    if (_column == 1 &&
        _lineNumber > 1 &&
        text.getLineLength(_lineNumber) > 0) {
      // This one has only text that was behind the change.
      _lineNumber--;
      _column = _kUnknownEnd;
    }
    forgetEnd();
  }
}

/// The changes of one edit, as anchors follow them. They go from the end of the text
/// to its start, and all are in [_text] already.
class TextAnchorChanges(
  final List<ModelContentChange> _changes,
  final ITextModel _text,
) {
  /// How many lines come with each change and those after it in the list.
  final List<int> _newLines = _countNewLines(_changes);

  static List<int> _countNewLines(List<ModelContentChange> changes) {
    final result = List.filled(changes.length, 0);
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
    final first = _findFirstUpTo(anchor._lineNumber + 1);
    if (first == _changes.length || _moveWithLinesAbove(anchor, first)) {
      return false;
    }
    var hasLostLine = false;
    var i = first;
    do {
      hasLostLine = anchor._follow(_changes[i++], hasLostLine: hasLostLine);
    } while (i < _changes.length && !_moveWithLinesAbove(anchor, i));
    if (hasLostLine) {
      anchor._findLine(_text);
    }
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
