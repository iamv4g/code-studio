import 'dart:math' as math;

/// What the view keeps of a line that it shows.
abstract interface class IVisibleLine {
  /// The line has another text, other tokens or other decorations, and is
  /// prepared again before it is drawn.
  void invalidate();

  /// The line is no longer shown.
  void dispose();
}

/// The lines that the view shows, one after the other.
///
/// It follows the changes of the text, so that a line that is only moved keeps
/// what was prepared for it. It disposes of each line that it lets go.
class VisibleLines<T extends IVisibleLine>(final T Function() _createLine) {
  int _startLineNumber = 1;
  List<T> _lines = [];

  int get startLineNumber => _startLineNumber;

  /// The last line, before [startLineNumber] if there is none.
  int get endLineNumber => _startLineNumber + _lines.length - 1;

  /// The line with this number, or null if it is not shown.
  T? operator [](int lineNumber) =>
      lineNumber < _startLineNumber || lineNumber > endLineNumber
      ? null
      : _lines[lineNumber - _startLineNumber];

  Iterable<T> get lines => _lines;

  void clear() {
    _disposeAll(_lines);
    _startLineNumber = 1;
    _lines = [];
  }

  /// Shows the lines from [start] to [end], with those of them that were shown
  /// before.
  void show(int start, int end) {
    final keptStart = math.max(start, _startLineNumber);
    final keptEnd = math.min(end, endLineNumber);
    if (keptStart > keptEnd) {
      _disposeAll(_lines);
      _lines = [for (var i = start; i <= end; i++) _createLine()];
    } else {
      final from = keptStart - _startLineNumber;
      final to = keptEnd + 1 - _startLineNumber;
      if (from > 0) {
        _disposeAll(_lines.getRange(0, from));
      }
      _disposeAll(_lines.getRange(to, _lines.length));
      _lines = [
        for (var i = start; i < keptStart; i++) _createLine(),
        ..._lines.getRange(from, to),
        for (var i = keptEnd; i < end; i++) _createLine(),
      ];
    }
    _startLineNumber = start;
  }

  void deleteLines(int from, int to) {
    if (_lines.isEmpty || from > endLineNumber) {
      return;
    }
    final start = _startLineNumber;
    if (to >= start) {
      _remove(
        math.max(from, start) - start,
        math.min(to, endLineNumber) + 1 - start,
      );
    }
    if (from < start) {
      _startLineNumber -= math.min(to + 1, start) - from;
    }
  }

  /// Makes room for new lines. The view stays as large as it is, so that they
  /// push others out at the end.
  void insertLines(int from, int to) {
    if (_lines.isEmpty || from > endLineNumber) {
      return;
    }
    final count = to - from + 1;
    if (from <= _startLineNumber) {
      _startLineNumber += count;
      return;
    }
    final index = from - _startLineNumber;
    if (index + count >= _lines.length) {
      _remove(index, _lines.length);
      return;
    }
    _remove(_lines.length - count, _lines.length);
    _lines.insertAll(index, [for (var i = 0; i < count; i++) _createLine()]);
  }

  /// Tells whether one of these lines is shown.
  bool invalidateLines(int from, int to) {
    final start = math.max(from, _startLineNumber);
    final end = math.min(to, endLineNumber);
    for (var lineNumber = start; lineNumber <= end; lineNumber++) {
      _lines[lineNumber - _startLineNumber].invalidate();
    }
    return start <= end;
  }

  void _remove(int from, int to) {
    _disposeAll(_lines.getRange(from, to));
    _lines.removeRange(from, to);
  }

  static void _disposeAll(Iterable<IVisibleLine> lines) {
    for (final line in lines) {
      line.dispose();
    }
  }
}
