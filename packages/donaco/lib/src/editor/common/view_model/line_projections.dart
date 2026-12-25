import 'dart:math' as math;
import 'dart:typed_data';

import 'model_line_projection.dart';

/// A place in the view: a line of the text, and which of its lines in the view
/// it is, counted from 0.
typedef ViewLineInfo = ({int lineNumber, int outputLineIndex});

/// The [ModelLineProjection]s of all lines of a text, by their line numbers
/// from 1 on.
///
/// They are in blocks, each with the number of its lines in the view, so that an
/// edit concerns one block and not all lines behind it, and hidden lines are
/// skipped by whole blocks.
class LineProjections(
  int length,
  ModelLineProjection Function(int lineNumber) create,
) {
  static const _usualLength = 256;
  static const _maxLength = 512;

  final List<_Block> _blocks = [
    for (var start = 0; start < length; start += _usualLength)
      _Block([
        for (
          var line = start + 1;
          line <= math.min(start + _usualLength, length);
          line++
        )
          create(line),
      ]),
  ];

  /// The first blocks whose starts can be trusted.
  int _validBlocks = 0;

  int _length = length;

  /// The number of lines of the text.
  int get length => _length;

  /// The number of lines of the view.
  int get viewLineCount {
    if (_blocks.isEmpty) {
      return 0;
    }
    _validateStarts();
    return _blocks.last.viewStart + _blocks.last.viewLineCount;
  }

  void _validateStarts() {
    for (; _validBlocks < _blocks.length; _validBlocks++) {
      final block = _blocks[_validBlocks];
      if (_validBlocks == 0) {
        block.start = block.viewStart = 0;
      } else {
        final previous = _blocks[_validBlocks - 1];
        block
          ..start = previous.start + previous.lines.length
          ..viewStart = previous.viewStart + previous.viewLineCount;
      }
    }
  }

  void _invalidateFrom(int blockIndex) =>
      _validBlocks = math.min(_validBlocks, blockIndex);

  /// The index of the last block whose [start] is not above [value].
  int _findBlock(int value, int Function(_Block block) start) {
    _validateStarts();
    var low = 0;
    var high = _blocks.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (start(_blocks[middle]) <= value) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  int _findBlockOfLine(int lineNumber) => _findBlock(
    RangeError.checkValueInInterval(lineNumber, 1, _length) - 1,
    _start,
  );

  static int _start(_Block block) => block.start;
  static int _viewStart(_Block block) => block.viewStart;

  ModelLineProjection operator [](int lineNumber) {
    final block = _blocks[_findBlockOfLine(lineNumber)];
    return block.lines[lineNumber - 1 - block.start];
  }

  void operator []=(int lineNumber, ModelLineProjection line) {
    final index = _findBlockOfLine(lineNumber);
    final block = _blocks[index];
    if (block.replace(lineNumber - 1 - block.start, line)) {
      _invalidateFrom(index + 1);
    }
  }

  /// The number of lines of the view before the line [lineNumber] of the text.
  int getViewLineCountBefore(int lineNumber) {
    final block = _blocks[_findBlockOfLine(lineNumber)];
    return block.viewStart +
        block.getViewLineCountBefore(lineNumber - 1 - block.start);
  }

  /// Finds a line of the view, counted from 1.
  ViewLineInfo getViewLineInfo(int viewLineNumber) {
    final block = _blocks[_findBlock(viewLineNumber - 1, _viewStart)];
    final (:index, :outputLineIndex) = block.findViewLine(
      viewLineNumber - 1 - block.viewStart,
    );
    return (
      lineNumber: block.start + index + 1,
      outputLineIndex: outputLineIndex,
    );
  }

  /// The last line that is visible, from [lineNumber] on to the start of the
  /// text. Null if there is none.
  int? findVisibleUpwards(int lineNumber) {
    var blockIndex = _findBlockOfLine(lineNumber);
    var index = lineNumber - 1 - _blocks[blockIndex].start;
    while (true) {
      final block = _blocks[blockIndex];
      if (!block.isHidden) {
        for (; index >= 0; index--) {
          if (block.lines[index].isVisible) {
            return block.start + index + 1;
          }
        }
      }
      if (blockIndex == 0) {
        return null;
      }
      blockIndex--;
      index = _blocks[blockIndex].lines.length - 1;
    }
  }

  /// The first line that is visible, or hidden, from [lineNumber] on to the end
  /// of the text. Null if there is none.
  int? findDownwards(int lineNumber, {required bool isVisible}) {
    if (lineNumber > _length) {
      return null;
    }
    var blockIndex = _findBlockOfLine(lineNumber);
    var index = lineNumber - 1 - _blocks[blockIndex].start;
    for (; blockIndex < _blocks.length; blockIndex++) {
      final block = _blocks[blockIndex];
      if (!(isVisible ? block.isHidden : block.isVisible)) {
        for (; index < block.lines.length; index++) {
          if (block.lines[index].isVisible == isVisible) {
            return block.start + index + 1;
          }
        }
      }
      index = 0;
    }
    return null;
  }

  /// Puts [lines] before the line [lineNumber], or behind the last one.
  void insertAll(int lineNumber, List<ModelLineProjection> lines) {
    RangeError.checkValueInInterval(lineNumber, 1, _length + 1);
    if (lines.isEmpty) {
      return;
    }
    if (_blocks.isEmpty) {
      _blocks.add(_Block([]));
    }
    // Behind the last line of a block, and not before the first of the next
    final index = _findBlock(math.max(0, lineNumber - 2), _start);
    final block = _blocks[index];
    block.insertAll(lineNumber - 1 - block.start, lines);
    _length += lines.length;
    if (block.lines.length > _maxLength) {
      _blocks.replaceRange(index, index + 1, block.split(_usualLength));
      _invalidateFrom(index);
    } else {
      _invalidateFrom(index + 1);
    }
  }

  /// Removes the lines from [from] to [to].
  void removeRange(int from, int to) {
    RangeError.checkValueInInterval(to, 1, _length);
    if (to < from) {
      return;
    }
    final first = _findBlockOfLine(from);
    final last = _findBlockOfLine(to);
    for (var index = first; index <= last; index++) {
      final block = _blocks[index];
      block.removeRange(
        math.max(0, from - 1 - block.start),
        math.min(block.lines.length, to - block.start),
      );
    }
    _length -= to - from + 1;
    // Those between are empty, and the two at the ends may be small.
    final merged = [
      for (var index = first; index <= last; index++)
        if (_blocks[index].lines.isNotEmpty) _blocks[index],
    ];
    var end = last + 1;
    if (end < _blocks.length) {
      merged.add(_blocks[end++]);
    }
    for (var i = merged.length - 1; i > 0; i--) {
      if (merged[i - 1].lines.length + merged[i].lines.length <= _usualLength) {
        merged[i - 1].insertAll(merged[i - 1].lines.length, merged[i].lines);
        merged.removeAt(i);
      }
    }
    _blocks.replaceRange(first, end, merged);
    _invalidateFrom(first);
  }

  /// Hides the lines of [ranges] and shows all others. The ranges are in order
  /// and do not touch each other.
  void setHidden(List<({int from, int to})> ranges) {
    _validateStarts();
    var next = 0;
    for (final (index, block) in _blocks.indexed) {
      final start = block.start + 1;
      final end = block.start + block.lines.length;
      while (next < ranges.length && ranges[next].to < start) {
        next++;
      }
      final range = next < ranges.length ? ranges[next] : null;
      final bool changed;
      if (range == null || range.from > end) {
        changed = !block.isVisible && block.setHidden((_) => false);
      } else if (range.from <= start && range.to >= end) {
        changed = !block.isHidden && block.setHidden((_) => true);
      } else {
        var current = next;
        changed = block.setHidden((i) {
          while (current < ranges.length && ranges[current].to < start + i) {
            current++;
          }
          return current < ranges.length && ranges[current].from <= start + i;
        });
      }
      if (changed) {
        _invalidateFrom(index + 1);
      }
    }
  }
}

/// Some lines after one another.
class _Block(final List<ModelLineProjection> lines) {
  /// The numbers of lines of the text and of the view before it.
  int start = 0;
  int viewStart = 0;

  int viewLineCount = 0;
  int _hiddenCount = 0;

  /// The number of lines of the view before each line, and that of all.
  Uint32List? _viewStarts;

  this {
    _count();
  }

  void _count() {
    viewLineCount = 0;
    _hiddenCount = 0;
    for (final line in lines) {
      _add(line, 1);
    }
    _viewStarts = null;
  }

  void _add(ModelLineProjection line, int sign) {
    viewLineCount += sign * line.viewLineCount;
    if (!line.isVisible) {
      _hiddenCount += sign;
    }
  }

  bool get isHidden => _hiddenCount == lines.length;
  bool get isVisible => _hiddenCount == 0;

  /// Whether each line is one in the view, as most are.
  bool get _isPlain => _hiddenCount == 0 && viewLineCount == lines.length;

  Uint32List _computeViewStarts() {
    final result = Uint32List(lines.length + 1);
    var sum = 0;
    for (var i = 0; i < lines.length; i++) {
      result[i] = sum;
      sum += lines[i].viewLineCount;
    }
    result[lines.length] = sum;
    return result;
  }

  int getViewLineCountBefore(int index) =>
      _isPlain ? index : (_viewStarts ??= _computeViewStarts())[index];

  ({int index, int outputLineIndex}) findViewLine(int viewLine) {
    if (_isPlain) {
      return (index: viewLine, outputLineIndex: 0);
    }
    final viewStarts = _viewStarts ??= _computeViewStarts();
    // The last line that does not start behind it. A hidden line starts where
    // the next one does.
    var low = 0;
    var high = lines.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (viewStarts[middle] <= viewLine) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return (index: low, outputLineIndex: viewLine - viewStarts[low]);
  }

  /// Returns whether the number of lines in the view has changed.
  bool replace(int index, ModelLineProjection line) {
    final before = viewLineCount;
    _add(lines[index], -1);
    lines[index] = line;
    _add(line, 1);
    if (viewLineCount == before) {
      return false;
    }
    _viewStarts = null;
    return true;
  }

  void insertAll(int index, List<ModelLineProjection> added) {
    lines.insertAll(index, added);
    for (final line in added) {
      _add(line, 1);
    }
    _viewStarts = null;
  }

  void removeRange(int from, int to) {
    for (var i = from; i < to; i++) {
      _add(lines[i], -1);
    }
    lines.removeRange(from, to);
    _viewStarts = null;
  }

  Iterable<_Block> split(int length) => [
    for (var from = 0; from < lines.length; from += length)
      _Block(lines.sublist(from, math.min(from + length, lines.length))),
  ];

  /// Returns whether a line has changed.
  bool setHidden(bool Function(int index) isHidden) {
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final hides = isHidden(i);
      if (lines[i].isVisible == hides) {
        lines[i] = lines[i].copyWith(isVisible: !hides);
        changed = true;
      }
    }
    if (changed) {
      _count();
    }
    return changed;
  }
}
