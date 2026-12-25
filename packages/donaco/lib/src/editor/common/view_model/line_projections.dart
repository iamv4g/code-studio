import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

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

  /// The numbers of lines of the text and of the view before each block.
  Uint32List _starts = Uint32List(0);
  Uint32List _viewStarts = Uint32List(0);

  /// The first blocks whose starts can be trusted.
  int _validBlocks = 0;

  /// The block that was found last. Most questions are about lines near each
  /// other.
  int _lastBlock = 0;

  int _length = length;

  /// How many lines each block has.
  @visibleForTesting
  List<int> get blockLengths => [
    for (final block in _blocks) block.lines.length,
  ];

  /// The number of lines of the text.
  int get length => _length;

  /// The number of lines of the view.
  int get viewLineCount {
    if (_blocks.isEmpty) {
      return 0;
    }
    _validateStarts();
    return _viewStarts[_blocks.length - 1] + _blocks.last.viewLineCount;
  }

  void _validateStarts() {
    if (_validBlocks >= _blocks.length) {
      return;
    }
    if (_starts.length < _blocks.length) {
      // With room for more, so that this is rare
      final length = _blocks.length * 2;
      _starts = Uint32List(length)..setRange(0, _validBlocks, _starts);
      _viewStarts = Uint32List(length)..setRange(0, _validBlocks, _viewStarts);
    }
    for (; _validBlocks < _blocks.length; _validBlocks++) {
      // Before the first there is nothing.
      if (_validBlocks > 0) {
        final previous = _validBlocks - 1;
        final block = _blocks[previous];
        _starts[_validBlocks] = _starts[previous] + block.lines.length;
        _viewStarts[_validBlocks] = _viewStarts[previous] + block.viewLineCount;
      }
    }
  }

  void _invalidateFrom(int blockIndex) =>
      _validBlocks = math.min(_validBlocks, blockIndex);

  /// The index of the last block that starts at [value] or before it.
  int _findBlock(Uint32List starts, int value) {
    final last = _lastBlock;
    if (last < _blocks.length &&
        starts[last] <= value &&
        (last + 1 == _blocks.length || starts[last + 1] > value)) {
      return last;
    }
    return _lastBlock = starts.findLastUpTo(value, _blocks.length);
  }

  int _findBlockOfLine(int lineNumber) {
    RangeError.checkValueInInterval(lineNumber, 1, _length);
    _validateStarts();
    return _findBlock(_starts, lineNumber - 1);
  }

  ModelLineProjection operator [](int lineNumber) {
    final index = _findBlockOfLine(lineNumber);
    return _blocks[index].lines[lineNumber - 1 - _starts[index]];
  }

  void operator []=(int lineNumber, ModelLineProjection line) {
    final index = _findBlockOfLine(lineNumber);
    final block = _blocks[index];
    if (block.replace(lineNumber - 1 - _starts[index], line)) {
      _invalidateFrom(index + 1);
    }
  }

  /// The line [lineNumber] with the number of lines of the view before it.
  ({ModelLineProjection line, int viewLinesBefore}) find(int lineNumber) {
    final blockIndex = _findBlockOfLine(lineNumber);
    final block = _blocks[blockIndex];
    final index = lineNumber - 1 - _starts[blockIndex];
    return (
      line: block.lines[index],
      viewLinesBefore:
          _viewStarts[blockIndex] + block.getViewLineCountBefore(index),
    );
  }

  /// The number of lines of the view before the line [lineNumber] of the text.
  int getViewLineCountBefore(int lineNumber) {
    final index = _findBlockOfLine(lineNumber);
    return _viewStarts[index] +
        _blocks[index].getViewLineCountBefore(lineNumber - 1 - _starts[index]);
  }

  /// Finds a line of the view, counted from 1.
  ViewLineInfo getViewLineInfo(int viewLineNumber) {
    _validateStarts();
    final blockIndex = _findBlock(_viewStarts, viewLineNumber - 1);
    final (:index, :outputLineIndex) = _blocks[blockIndex].findViewLine(
      viewLineNumber - 1 - _viewStarts[blockIndex],
    );
    return (
      lineNumber: _starts[blockIndex] + index + 1,
      outputLineIndex: outputLineIndex,
    );
  }

  /// The last line that is visible, from [lineNumber] on to the start of the
  /// text. Null if there is none.
  int? findVisibleUpwards(int lineNumber) {
    var blockIndex = _findBlockOfLine(lineNumber);
    var index = lineNumber - 1 - _starts[blockIndex];
    while (true) {
      final block = _blocks[blockIndex];
      if (!block.isHidden) {
        for (; index >= 0; index--) {
          if (block.lines[index].isVisible) {
            return _starts[blockIndex] + index + 1;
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

  /// The first line that is visible, or hidden, from [lineNumber] on to the line
  /// [to] or the end of the text. Null if there is none.
  int? findDownwards(int lineNumber, {required bool isVisible, int? to}) {
    final last = math.min(to ?? _length, _length);
    if (lineNumber > last) {
      return null;
    }
    var blockIndex = _findBlockOfLine(lineNumber);
    var index = lineNumber - 1 - _starts[blockIndex];
    for (
      ;
      blockIndex < _blocks.length && _starts[blockIndex] < last;
      blockIndex++
    ) {
      final block = _blocks[blockIndex];
      if (!(isVisible ? block.isHidden : block.isVisible)) {
        final lines = block.lines;
        final end = math.min(lines.length, last - _starts[blockIndex]);
        for (; index < end; index++) {
          if (lines[index].isVisible == isVisible) {
            return _starts[blockIndex] + index + 1;
          }
        }
      }
      index = 0;
    }
    return null;
  }

  /// The lines that are hidden, in their order.
  List<({int from, int to})> get hiddenLines {
    final result = <({int from, int to})>[];
    var from = findDownwards(1, isVisible: false);
    while (from != null) {
      final end = findDownwards(from, isVisible: true) ?? _length + 1;
      result.add((from: from, to: end - 1));
      from = findDownwards(end, isVisible: false);
    }
    return result;
  }

  /// Whether the lines of [ranges] are hidden and all others visible. The ranges
  /// are in order and do not touch each other.
  bool areHidden(List<({int from, int to})> ranges) {
    var others = 0;
    for (final block in _blocks) {
      others += block.hiddenCount;
    }
    for (final (:from, :to) in ranges) {
      if (to > _length ||
          findDownwards(from, isVisible: true, to: to) != null) {
        return false;
      }
      others -= to - from + 1;
    }
    return others == 0;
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
    _validateStarts();
    final index = _findBlock(_starts, math.max(0, lineNumber - 2));
    final block = _blocks[index]
      ..insertAll(lineNumber - 1 - _starts[index], lines);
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
    if (to < from) {
      return;
    }
    RangeError.checkValueInInterval(to, 1, _length);
    final first = _findBlockOfLine(from);
    final last = _findBlockOfLine(to);
    for (var index = first; index <= last; index++) {
      final block = _blocks[index];
      block.removeRange(
        math.max(0, from - 1 - _starts[index]),
        math.min(block.lines.length, to - _starts[index]),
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
      final start = _starts[index] + 1;
      final end = _starts[index] + block.lines.length;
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

extension on Uint32List {
  /// The index of the last of the first [length] numbers, which are in order,
  /// that is not above [value]. The first one is 0.
  int findLastUpTo(int value, int length) {
    var low = 0;
    var high = length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (this[middle] <= value) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }
}

/// Some lines after one another.
class _Block(final List<ModelLineProjection> lines) {
  int viewLineCount = 0;
  int hiddenCount = 0;

  /// The number of lines of the view before each line.
  Uint32List? _viewStarts;

  this {
    _count();
  }

  void _count() {
    viewLineCount = 0;
    hiddenCount = 0;
    for (final line in lines) {
      _add(line, 1);
    }
    _viewStarts = null;
  }

  void _add(ModelLineProjection line, int sign) {
    viewLineCount += sign * line.viewLineCount;
    if (!line.isVisible) {
      hiddenCount += sign;
    }
  }

  bool get isHidden => hiddenCount == lines.length;
  bool get isVisible => hiddenCount == 0;

  /// Whether each line is one in the view, as most are.
  bool get _isPlain => hiddenCount == 0 && viewLineCount == lines.length;

  Uint32List _computeViewStarts() {
    final result = Uint32List(lines.length);
    var sum = 0;
    for (var i = 0; i < lines.length; i++) {
      result[i] = sum;
      sum += lines[i].viewLineCount;
    }
    return result;
  }

  int getViewLineCountBefore(int index) =>
      _isPlain ? index : (_viewStarts ??= _computeViewStarts())[index];

  ({int index, int outputLineIndex}) findViewLine(int viewLine) {
    if (_isPlain) {
      return (index: viewLine, outputLineIndex: 0);
    }
    final viewStarts = _viewStarts ??= _computeViewStarts();
    // A hidden line starts where the next one does.
    final index = viewStarts.findLastUpTo(viewLine, lines.length);
    return (index: index, outputLineIndex: viewLine - viewStarts[index]);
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
    for (final part in lines.slices(length)) _Block([...part]),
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
