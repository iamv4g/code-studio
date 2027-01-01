import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../../base/common/char_code.dart';
import '../../../../base/common/platform.dart';
import '../../../../base/common/strings.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../model.dart';
import '../text_model_search.dart';
import 'rb_tree_base.dart';

const int _kAverageBufferSize = 65535;

/// How many characters of a piece a search for a text looks at first.
const int _kFirstLengthToSearch = 512;

final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

/// The starts of the lines of a text, and what [createLineStarts] saw there.
class const LineStarts(
  final Uint32List lineStarts, {
  required final int cr,
  required final int lf,
  required final int crlf,
  required final bool isBasicAscii,
});

/// The starts of the lines of a text that grows.
class _LineStartsBuilder {
  /// Only the first [count] are in use.
  Uint32List lineStarts = Uint32List(16);

  /// The first line starts at 0.
  int count = 1;

  void add(int lineStart) {
    if (count == lineStarts.length) {
      lineStarts = Uint32List(2 * count)..setRange(0, count, lineStarts);
    }
    lineStarts[count++] = lineStart;
  }

  /// Adds the start of the line after each line ending of [text], which starts
  /// at [offset].
  void addText(String text, int offset) {
    for (var i = 0, len = text.length; i < len; i++) {
      final chr = text.codeUnitAt(i);
      if (chr == CharCode.carriageReturn) {
        if (i + 1 < len && text.codeUnitAt(i + 1) == CharCode.lineFeed) {
          i++; // skip \n
        }
        add(offset + i + 1);
      } else if (chr == CharCode.lineFeed) {
        add(offset + i + 1);
      }
    }
  }

  Uint32List build() => lineStarts.sublist(0, count);
}

/// Returns the starts of the lines of [text].
Uint32List createLineStartsFast(String text) =>
    (_LineStartsBuilder()..addText(text, 0)).build();

/// Returns the starts of the lines of [text], and counts the line endings.
LineStarts createLineStarts(String text) {
  final lineStarts = _LineStartsBuilder();
  var cr = 0;
  var lf = 0;
  var crlf = 0;
  var isBasicAscii = true;
  for (var i = 0, len = text.length; i < len; i++) {
    final chr = text.codeUnitAt(i);
    if (chr == CharCode.carriageReturn) {
      if (i + 1 < len && text.codeUnitAt(i + 1) == CharCode.lineFeed) {
        // \r\n... case
        crlf++;
        i++; // skip \n
      } else {
        // \r... case
        cr++;
      }
      lineStarts.add(i + 1);
    } else if (chr == CharCode.lineFeed) {
      lf++;
      lineStarts.add(i + 1);
    } else if (chr != CharCode.tab && (chr < 32 || chr > 126)) {
      isBasicAscii = false;
    }
  }
  return LineStarts(
    lineStarts.build(),
    cr: cr,
    lf: lf,
    crlf: crlf,
    isBasicAscii: isBasicAscii,
  );
}

/// A place in a buffer.
class const BufferCursor(
  /// Line number in the buffer, from 0.
  final int line,

  /// Column number in the buffer, from 0.
  final int column,
) {
  static const zero = BufferCursor(0, 0);
}

/// A part of a buffer.
class const Piece(
  final int bufferIndex,
  final BufferCursor start,
  final BufferCursor end, {
  required final int lineFeedCount,
  required final int length,
}) {
  static const empty = Piece(
    0,
    BufferCursor.zero,
    BufferCursor.zero,
    lineFeedCount: 0,
    length: 0,
  );
}

/// A place in a piece.
class const _NodePosition(
  final TreeNode node,

  /// The offset in the piece of [node].
  final int remainder,
);

/// A text that pieces are parts of, with the starts of its lines.
sealed class _Buffer {
  int get length;

  /// The offsets where the lines start. After [lineCount] of them there can be
  /// free places.
  Uint32List get lineStarts;

  /// The number of lines, which is one more than that of line endings.
  int get lineCount;

  /// Returns the code unit at [offset], or -1 outside of the text.
  int codeUnitAt(int offset);

  /// The text from [start] to [end], which are in the text and in order.
  String _read(int start, int end);

  /// Like `substring` of JavaScript: a place outside of the text is moved into
  /// it, and [start] and [end] may be in any order.
  String substring(int start, int end) {
    if (0 <= start && start <= end && end <= length) {
      return _read(start, end);
    }
    start = start.clamp(0, length);
    end = end.clamp(0, length);
    return start <= end ? _read(start, end) : _read(end, start);
  }

  int offsetAt(BufferCursor cursor) => lineStarts[cursor.line] + cursor.column;
}

/// A text that never changes, such as a part of a file.
class TextChunk(final String text, @override final Uint32List lineStarts)
    extends _Buffer {
  new of(String text) : this(text, createLineStartsFast(text));

  @override
  int get length => text.length;

  @override
  int get lineCount => lineStarts.length;

  /// The piece with the whole text, for the buffer at [bufferIndex].
  Piece _piece(int bufferIndex) {
    final lineFeedCount = lineCount - 1;
    return Piece(
      bufferIndex,
      BufferCursor.zero,
      BufferCursor(lineFeedCount, length - lineStarts.last),
      lineFeedCount: lineFeedCount,
      length: length,
    );
  }

  @override
  int codeUnitAt(int offset) =>
      offset >= 0 && offset < text.length ? text.codeUnitAt(offset) : -1;

  @override
  String _read(int start, int end) => text.substring(start, end);
}

/// The text of small insertions, which only grows.
///
/// Upstream adds to one string, which V8 does without copying it. The VM copies
/// both parts, so that the text is in blocks here, and what was added is only
/// joined when it is read. An insertion then costs the same however long the
/// text is.
class _ChangeBuffer extends _Buffer {
  /// Most lines are in one block, and to copy a block is a small part of the
  /// work for an edit.
  static const _blockBits = 8;
  static const _blockLength = 1 << _blockBits;

  final _lineStarts = _LineStartsBuilder();

  /// All of these have [_blockLength], but not the last one, which is shorter.
  final List<String> _blocks = [''];

  /// The text after [_blocks], in the parts in which it was added.
  final List<String> _added = [];

  @override
  int length = 0;

  @override
  Uint32List get lineStarts => _lineStarts.lineStarts;

  @override
  int get lineCount => _lineStarts.count;

  int get lastLineStart => lineStarts[lineCount - 1];

  /// Forgets the last line ending, which becomes a part of the next one.
  void removeLastLineStart() => _lineStarts.count--;

  void add(String text) {
    _lineStarts.addText(text, length);
    _added.add(text);
    length += text.length;
  }

  /// Returns the blocks with the whole text.
  List<String> _joined() {
    if (_added.isNotEmpty) {
      final last = _blocks.removeLast();
      final text = _added.length == 1
          ? last + _added.single
          : last + _added.join();
      _added.clear();
      var start = 0;
      for (; text.length - start >= _blockLength; start += _blockLength) {
        _blocks.add(text.substring(start, start + _blockLength));
      }
      _blocks.add(text.substring(start));
    }
    return _blocks;
  }

  @override
  int codeUnitAt(int offset) {
    if (offset < 0 || offset >= length) {
      return -1;
    }
    // Who types asks for the character before the cursor with each key.
    if (_added.isNotEmpty) {
      final last = _added.last;
      final index = offset - (length - last.length);
      if (index >= 0) {
        return last.codeUnitAt(index);
      }
    }
    return _joined()[offset >> _blockBits].codeUnitAt(
      offset & _blockLength - 1,
    );
  }

  @override
  String _read(int start, int end) {
    if (_added.isNotEmpty) {
      final last = _added.last;
      final lastStart = length - last.length;
      if (start >= lastStart) {
        return last.substring(start - lastStart, end - lastStart);
      }
    }
    final blocks = _joined();
    final first = start >> _blockBits;
    final last = end >> _blockBits;
    final firstStart = start & _blockLength - 1;
    final lastEnd = end & _blockLength - 1;
    if (first == last) {
      return blocks[first].substring(firstStart, lastEnd);
    }
    final result = StringBuffer(blocks[first].substring(firstStart));
    for (var i = first + 1; i < last; i++) {
      result.write(blocks[i]);
    }
    result.write(blocks[last].substring(0, lastEnd));
    return result.toString();
  }
}

/// The text of long lines in blocks, to join a line again after an edit.
///
/// The VM cuts a text of ASCII character by character, which takes about ten
/// times as long as to join texts. An edit changes only what is between two
/// blocks. The text of a chunk never changes, so that a block stays right.
class _LineBlocks {
  static const _blockBits = 10;
  static const _blockLength = 1 << _blockBits;

  /// With less the blocks gain little.
  static const _minLength = 4 * _blockLength;

  /// When there are so many, all go.
  static const _maxCount = 1 << 10;

  /// With more the gain is small and the first edit takes longer. The two parts
  /// of a line that is edited in the middle have a place together.
  static const _maxLength = _maxCount * _blockLength ~/ 2;

  final Map<TextChunk, List<String?>> _blocks = .identity();

  /// How many blocks there are. The tree calls [forget] before it reads a line.
  late int count;

  /// The same as [count], but counted, for the tests.
  int get keptCount =>
      _blocks.values.expand((blocks) => blocks.nonNulls).length;

  void forget() {
    _blocks.clear();
    count = 0;
  }

  List<String?> _blocksOf(TextChunk chunk) =>
      _blocks[chunk] ??= .filled(chunk.length >> _blockBits, null);

  /// Adds the text of [buffer] from [start] to [end], which is a part of a line,
  /// to [result].
  void write(StringBuffer result, _Buffer buffer, int start, int end) {
    final length = end - start;
    if (kIsDart2js ||
        buffer is! TextChunk ||
        length < _minLength ||
        length > _maxLength ||
        // The VM does not copy the whole text.
        length == buffer.length) {
      result.write(buffer.substring(start, end));
      return;
    }
    var blocks = _blocksOf(buffer);
    // The start of the next block, or of this one if the part starts there
    var from = (start + _blockLength - 1) >> _blockBits << _blockBits;
    result.write(buffer.substring(start, from));
    for (; from + _blockLength <= end; from += _blockLength) {
      final index = from >> _blockBits;
      var block = blocks[index];
      if (block == null) {
        if (count == _maxCount) {
          forget();
          blocks = _blocksOf(buffer);
        }
        block = buffer.substring(from, from + _blockLength);
        blocks[index] = block;
        count++;
      }
      result.write(block);
    }
    result.write(buffer.substring(from, end));
  }
}

/// Readonly snapshot for piece tree.
///
/// The pieces are immutable and the buffers only grow, so that it keeps its text
/// when the tree changes. As upstream, there is one exception: a `\n` that is
/// typed after a `\r` can become part of it, because the line ending moves the
/// end of the piece that has the `\r`.
class _PieceTreeSnapshot implements ITextSnapshot {
  new(PieceTreeBase tree, this._bom)
    : _buffers = tree._buffers,
      _pieces = [for (final node in tree.tree.nodes) node.piece];

  final List<_Buffer> _buffers;
  final List<Piece> _pieces;
  final String _bom;
  int _index = 0;

  @override
  String? read() {
    final index = _index++;
    final bom = index == 0 ? _bom : '';
    if (index < _pieces.length) {
      return bom + _pieces[index]._textIn(_buffers);
    }
    return index == 0 ? bom : null;
  }
}

extension on Piece {
  String _textIn(List<_Buffer> buffers) {
    final buffer = buffers[bufferIndex];
    return buffer.substring(buffer.offsetAt(start), buffer.offsetAt(end));
  }
}

/// The node that was looked up last.
class const _CacheEntry(
  final TreeNode node,
  final int nodeStartOffset, [
  final int? nodeStartLineNumber,
]) {
  bool containsOffset(int offset) =>
      nodeStartOffset <= offset &&
      nodeStartOffset + node.piece.length >= offset;
}

/// A text as a balanced tree of pieces of buffers, so that an edit copies only
/// the text it inserts.
class PieceTreeBase {
  new(List<TextChunk> chunks, String eol, {required bool eolNormalized}) {
    _create(chunks, eol, eolNormalized: eolNormalized);
  }

  /// The pieces of the text.
  RedBlackTree get tree => _tree;
  late RedBlackTree _tree;

  /// The first one is the change buffer, the others never change.
  late List<_Buffer> _buffers;
  late _ChangeBuffer _changeBuffer;
  late int _lineCount;
  late int _length;
  late String _eol;

  /// Whether every line ending of the text is [eol].
  late bool _eolNormalized;
  late BufferCursor _lastChangeBufferPos;

  /// Upstream has a list, but never more than one entry.
  _CacheEntry? _searchCache;

  final _LineBlocks _lineBlocks = _LineBlocks();

  /// How many blocks of 1024 characters are kept for long lines.
  @visibleForTesting
  int get keptBlockCount => _lineBlocks.keptCount;

  /// The line that was read last, or null after a change of the text.
  int? _lastVisitedLineNumber;
  String _lastVisitedLine = '';

  void _forgetLastVisitedLine() {
    _lastVisitedLineNumber = null;
    _lastVisitedLine = '';
  }

  void _create(
    List<TextChunk> chunks,
    String eol, {
    required bool eolNormalized,
  }) {
    _buffers = [_changeBuffer = _ChangeBuffer()];
    _lastChangeBufferPos = BufferCursor.zero;
    _tree = RedBlackTree();
    _eol = eol;
    _eolNormalized = eolNormalized;

    TreeNode? lastNode;
    for (final chunk in chunks) {
      if (chunk.length > 0) {
        lastNode = _tree.insertRight(lastNode, chunk._piece(_buffers.length));
        _buffers.add(chunk);
      }
    }

    _searchCache = null;
    _lineBlocks.forget();
    _forgetLastVisitedLine();
    _computeBufferMetadata();
  }

  void _normalizeEol(String eol) {
    const min = _kAverageBufferSize - _kAverageBufferSize ~/ 3;
    const max = min * 2;

    var tempChunk = StringBuffer();
    final chunks = <TextChunk>[];
    void flush() => chunks.add(
      TextChunk.of(tempChunk.toString().replaceAll(_lineEnding, eol)),
    );

    for (final node in _tree.nodes) {
      final text = _nodeContent(node);
      if (tempChunk.length > min && tempChunk.length + text.length >= max) {
        flush();
        tempChunk = StringBuffer();
      }
      tempChunk.write(text);
    }
    if (tempChunk.isNotEmpty) {
      flush();
    }

    _create(chunks, eol, eolNormalized: true);
  }

  // #region Buffer API

  /// The line ending for new lines, `\n` or `\r\n`.
  String get eol => _eol;

  /// Replaces every line ending by [newEol].
  void setEol(String newEol) => _normalizeEol(newEol);

  ITextSnapshot createSnapshot(String bom) => _PieceTreeSnapshot(this, bom);

  /// Whether both have the same text.
  bool hasSameTextAs(PieceTreeBase other) {
    if (length != other.length || lineCount != other.lineCount) {
      return false;
    }

    var offset = 0;
    for (final node in _tree.nodes) {
      final text = _nodeContent(node);
      final start = other._nodeAt(offset);
      offset += text.length;
      if (text != other._valueBetween(start, other._nodeAt(offset))) {
        return false;
      }
    }
    return true;
  }

  int getOffsetAt(int lineNumber, int column) {
    var leftLength = 0; // inorder

    var x = _tree.root;
    while (x != kSentinel) {
      if (x.left != kSentinel && x.lineFeedsLeft + 1 >= lineNumber) {
        x = x.left;
      } else if (x.lineFeedsLeft + x.piece.lineFeedCount + 1 >= lineNumber) {
        // lineNumber >= 2
        return leftLength +
            x.sizeLeft +
            _accumulatedValue(x, lineNumber - x.lineFeedsLeft - 2) +
            column -
            1;
      } else {
        lineNumber -= x.lineFeedsLeft + x.piece.lineFeedCount;
        leftLength += x.sizeLeft + x.piece.length;
        x = x.right;
      }
    }

    return leftLength;
  }

  Position getPositionAt(int offset) {
    offset = math.max(0, offset);
    final originalOffset = offset;

    var lineFeedCount = 0;
    var x = _tree.root;
    while (x != kSentinel) {
      if (x.sizeLeft != 0 && x.sizeLeft >= offset) {
        x = x.left;
      } else if (x.sizeLeft + x.piece.length >= offset) {
        final (:index, :remainder) = _indexOf(x, offset - x.sizeLeft);
        final lineNumber = lineFeedCount + x.lineFeedsLeft + index + 1;
        return Position(
          lineNumber,
          index == 0
              ? originalOffset - getOffsetAt(lineNumber, 1) + 1
              : remainder + 1,
        );
      } else {
        offset -= x.sizeLeft + x.piece.length;
        lineFeedCount += x.lineFeedsLeft + x.piece.lineFeedCount;

        if (x.right == kSentinel) {
          // last node
          final lineNumber = lineFeedCount + 1;
          return Position(
            lineNumber,
            originalOffset - offset - getOffsetAt(lineNumber, 1) + 1,
          );
        }
        x = x.right;
      }
    }

    return const Position(1, 1);
  }

  /// Returns the text in [range], with [eol] as the line ending if it is given.
  String getValueInRange(Range range, [String? eol]) {
    if (range.isEmpty) {
      return '';
    }
    final value = _valueBetween(
      _nodeAtPosition(range.startLineNumber, range.startColumn)!,
      _nodeAtPosition(range.endLineNumber, range.endColumn)!,
    );
    return eol == null || (eol == _eol && _eolNormalized)
        ? value
        : value.replaceAll(_lineEnding, eol);
  }

  String _valueBetween(_NodePosition start, _NodePosition end) {
    var x = start.node;
    if (x == end.node) {
      return _textInNode(x, start.remainder, end.remainder);
    }

    final result = StringBuffer(
      _textInNode(x, start.remainder, x.piece.length),
    );
    for (x = x.next; x != kSentinel; x = x.next) {
      if (x == end.node) {
        result.write(_textInNode(x, 0, end.remainder));
        break;
      }
      result.write(_textInNode(x, 0, x.piece.length));
    }
    return result.toString();
  }

  /// Returns the text of [node] between two offsets in it.
  String _textInNode(TreeNode node, int start, int end) {
    final buffer = _bufferOf(node);
    final startOffset = buffer.offsetAt(node.piece.start);
    return buffer.substring(startOffset + start, startOffset + end);
  }

  _Buffer _bufferOf(TreeNode node) => _buffers[node.piece.bufferIndex];

  /// Returns the lines without their endings.
  List<String> getLinesContent() {
    final lines = <String>[];
    var currentLine = StringBuffer();
    var danglingCr = false;

    void endLine([String last = '']) {
      currentLine.write(last);
      lines.add(currentLine.toString());
      currentLine = StringBuffer();
    }

    for (final node in _tree.nodes) {
      final piece = node.piece;
      if (piece.length == 0) {
        continue;
      }

      final buffer = _buffers[piece.bufferIndex];
      final startLine = piece.start.line;
      final endLineIndex = piece.end.line;
      var startOffset = buffer.offsetAt(piece.start);
      final endOffset = startOffset + piece.length;

      if (danglingCr) {
        if (buffer.codeUnitAt(startOffset) == CharCode.lineFeed) {
          // pretend the \n was in the previous piece..
          startOffset++;
        }
        endLine();
        danglingCr = false;
        if (startOffset == endOffset) {
          continue;
        }
      }

      String lineText(int start, int nextLineStart) => _eolNormalized
          ? buffer.substring(start, nextLineStart - _eol.length)
          : _withoutLineEnding(buffer.substring(start, nextLineStart));

      if (startLine != endLineIndex) {
        // add the text before the first line start in this piece
        final nextLineStart = buffer.lineStarts[startLine + 1];
        endLine(
          // The piece may start in the line ending.
          _eolNormalized && nextLineStart - _eol.length < startOffset
              ? ''
              : lineText(startOffset, nextLineStart),
        );
        for (var line = startLine + 1; line < endLineIndex; line++) {
          lines.add(
            lineText(buffer.lineStarts[line], buffer.lineStarts[line + 1]),
          );
        }
        startOffset = buffer.lineStarts[endLineIndex];
      }

      danglingCr =
          !_eolNormalized &&
          buffer.codeUnitAt(endOffset - 1) == CharCode.carriageReturn;
      if (danglingCr && startOffset == endOffset) {
        // The last line ended with a \r, let's undo the push, it will be pushed
        // by next iteration
        currentLine.write(lines.removeLast());
      } else {
        currentLine.write(
          buffer.substring(startOffset, danglingCr ? endOffset - 1 : endOffset),
        );
      }
    }

    if (danglingCr) {
      endLine();
    }
    endLine();
    return lines;
  }

  /// The length of the text.
  int get length => _length;

  int get lineCount => _lineCount;

  /// Returns the line without its ending.
  String getLineContent(int lineNumber) {
    if (lineNumber == _lastVisitedLineNumber) {
      return _lastVisitedLine;
    }

    final String value;
    if (lineNumber == _lineCount) {
      value = getLineRawContent(lineNumber);
    } else if (_eolNormalized) {
      value = getLineRawContent(lineNumber, _eol.length);
    } else {
      value = _withoutLineEnding(getLineRawContent(lineNumber));
    }
    _lastVisitedLineNumber = lineNumber;
    return _lastVisitedLine = value;
  }

  static String _withoutLineEnding(String line) {
    var end = line.length;
    if (end > 0 && line.codeUnitAt(end - 1) == CharCode.lineFeed) {
      end--;
      if (end > 0 && line.codeUnitAt(end - 1) == CharCode.carriageReturn) {
        end--;
      }
    } else if (end > 0 && line.codeUnitAt(end - 1) == CharCode.carriageReturn) {
      end--;
    }
    return line.substring(0, end);
  }

  int _codeUnitAt(_NodePosition position) {
    var _NodePosition(:node, :remainder) = position;
    if (remainder == node.piece.length) {
      // the char we want to fetch is at the head of next node.
      node = node.next;
      remainder = 0;
      if (node == kSentinel) {
        throw RangeError('There is no character at the end of the text');
      }
    }
    final buffer = _bufferOf(node);
    return buffer.codeUnitAt(buffer.offsetAt(node.piece.start) + remainder);
  }

  /// Returns the code unit at [index], from 0, of a line.
  int getLineCharCode(int lineNumber, int index) =>
      _codeUnitAt(_nodeAtPosition(lineNumber, index + 1)!);

  /// Returns the length of a line without its ending.
  int getLineLength(int lineNumber) {
    var leftLength = 0;
    var line = lineNumber;
    var x = _tree.root;
    while (x != kSentinel) {
      final TreeNode(:piece, :lineFeedsLeft) = x;
      if (x.left != kSentinel && lineFeedsLeft + 1 >= line) {
        x = x.left;
      } else if (lineFeedsLeft + piece.lineFeedCount + 1 >= line) {
        // The line starts here, and most lines end in the same piece.
        final index = line - lineFeedsLeft - 1;
        final buffer = _bufferOf(x);
        final start = _lineEndIn(buffer, piece, index - 1);
        if (index < piece.lineFeedCount) {
          return _lineEndIn(buffer, piece, index) - start - _eol.length;
        }
        final startOffset =
            leftLength + x.sizeLeft + start - buffer.offsetAt(piece.start);
        return lineNumber == lineCount
            ? length - startOffset
            : getOffsetAt(lineNumber + 1, 1) - startOffset - _eol.length;
      } else {
        line -= lineFeedsLeft + piece.lineFeedCount;
        leftLength += x.sizeLeft + piece.length;
        x = x.right;
      }
    }
    return 0;
  }

  /// Returns the column of a line that is nearest to [column], or the one before
  /// if that is behind the first half of a surrogate pair.
  int validateColumn(int lineNumber, int column) {
    if (column <= 1) {
      return 1;
    }
    var line = lineNumber;
    var x = _tree.root;
    while (x != kSentinel) {
      final TreeNode(:piece, :lineFeedsLeft) = x;
      if (x.left != kSentinel && lineFeedsLeft + 1 >= line) {
        x = x.left;
      } else if (lineFeedsLeft + piece.lineFeedCount >= line) {
        // The line starts and ends here, as most lines do.
        final index = line - lineFeedsLeft - 1;
        final buffer = _bufferOf(x);
        final start = _lineEndIn(buffer, piece, index - 1);
        final length = _lineEndIn(buffer, piece, index) - start - _eol.length;
        return column > length
            ? length + 1
            : _beforePair(column, buffer.codeUnitAt(start + column - 2));
      } else if (lineFeedsLeft + piece.lineFeedCount + 1 == line) {
        return _validateColumnFrom(x, lineNumber, column);
      } else {
        line -= lineFeedsLeft + piece.lineFeedCount;
        x = x.right;
      }
    }
    return 1;
  }

  /// As [validateColumn], for the line that starts behind the last line ending
  /// of [node] and goes on after it, or is the last one.
  int _validateColumnFrom(TreeNode node, int lineNumber, int column) {
    final lineStart = _accumulatedValue(node, node.piece.lineFeedCount - 1);
    var length = node.piece.length - lineStart;
    // The place of the character before the column, once the length is enough
    var nodeBefore = node;
    var offsetBefore = lineStart + column - 2;
    var steps = 0;
    for (var x = node.next; column > length && x != kSentinel; x = x.next) {
      if (++steps > _maxSteps) {
        final start = getOffsetAt(lineNumber, 1);
        final end =
            _lineEndOffset(lineNumber) -
            (lineNumber == lineCount ? 0 : _eol.length);
        return column > end - start
            ? end - start + 1
            : _beforePair(column, getCharCode(start + column - 2));
      }
      if (column - 2 >= length) {
        nodeBefore = x;
        offsetBefore = column - 2 - length;
      }
      if (x.piece.lineFeedCount > 0) {
        length += _accumulatedValue(x, 0) - _eol.length;
        break;
      }
      length += x.piece.length;
    }
    if (column > length) {
      return length + 1;
    }
    final buffer = _bufferOf(nodeBefore);
    return _beforePair(
      column,
      buffer.codeUnitAt(buffer.offsetAt(nodeBefore.piece.start) + offsetBefore),
    );
  }

  static int _beforePair(int column, int codeUnitBefore) =>
      isHighSurrogate(codeUnitBefore) ? column - 1 : column;

  /// Returns the code unit at [offset].
  int getCharCode(int offset) => _codeUnitAt(_nodeAt(offset));

  /// Returns the text from [offset] to the end of a piece.
  String getNearestChunk(int offset) {
    var _NodePosition(:node, :remainder) = _nodeAt(offset);
    if (remainder == node.piece.length) {
      // the offset is at the head of next node.
      node = node.next;
      remainder = 0;
    }
    return _textInNode(node, remainder, node.piece.length);
  }

  /// Adds the matches in a part of [node], which starts at the position
  /// [startLineNumber] and [startColumn] of the text, to [result].
  void _findMatchesInNode(
    TreeNode node,
    Searcher searcher, {
    required int startLineNumber,
    required int startColumn,
    required BufferCursor startCursor,
    required BufferCursor endCursor,
    required bool captureMatches,
    required int limitResultCount,
    required List<FindMatch> result,
  }) {
    final buffer = _bufferOf(node);
    final startOffsetInBuffer = buffer.offsetAt(node.piece.start);
    final end = buffer.offsetAt(endCursor);
    // The matches come in their order.
    var lastLine = startCursor.line;

    /// Returns whether there are as many matches as wanted.
    bool add(Match match, int matchStart) {
      final cursor = _positionInBuffer(
        node,
        matchStart - startOffsetInBuffer,
        fromLine: lastLine,
      );
      lastLine = cursor.line;
      final lineNumber =
          startLineNumber + _lineFeedCount(buffer, startCursor, cursor);
      final column = cursor.line == startCursor.line
          ? cursor.column - startCursor.column + startColumn
          : cursor.column + 1;
      final matchLength = match.end - match.start;
      result.add(
        createFindMatch(
          Range(lineNumber, column, lineNumber, column + matchLength),
          match,
          captureMatches: captureMatches,
        ),
      );
      return result.length >= limitResultCount;
    }

    final start = buffer.offsetAt(startCursor);
    // The whole text of a chunk is not copied.
    final isWholeChunk =
        buffer is TextChunk && start == 0 && end == buffer.length;
    if (!isWholeChunk && searcher.isPlainText) {
      _findTextBetween(buffer, start, end, searcher, add);
      return;
    }

    // Without word separators upstream searches in the buffer from its start,
    // so that the pattern sees what is before the piece. To copy all of it for
    // each piece is slow here, and only a lookbehind sees more than the
    // character before.
    final textStart = searcher.wordSeparators != null
        ? start
        : searcher.looksBehind
        ? 0
        : math.max(0, start - 2);
    final searchText = buffer.substring(textStart, end);
    for (final match in searcher.matchesIn(searchText, start - textStart)) {
      final matchStart = textStart + match.start;
      // An empty match can be at the end, where the next piece starts.
      if (matchStart >= end || add(match, matchStart)) {
        return;
      }
    }
  }

  /// Calls [add] with each match of a plain text from [start] to [end] of
  /// [buffer] and its place, until that returns true.
  ///
  /// To copy all of it is slow if the first match is near, and a search in the
  /// buffer itself would go on behind the end, once for each piece without a
  /// match. So this searches in parts, each twice as long as the one before.
  void _findTextBetween(
    _Buffer buffer,
    int start,
    int end,
    Searcher searcher,
    bool Function(Match match, int matchStart) add,
  ) {
    final wordSeparators = searcher.wordSeparators;
    // Gives also what is no whole word, because the search goes on behind it.
    final parts = wordSeparators == null ? searcher : searcher.ofAnyText;
    var partStart = start;
    for (var length = _kFirstLengthToSearch; partStart < end; length *= 2) {
      final partEnd = partStart + length;
      // Two characters before are enough to see a surrogate pair and the border
      // of a word. For whole words upstream does not see what is before the
      // piece.
      final textStart = math.max(
        wordSeparators == null ? 0 : start,
        partStart - 2,
      );
      // A match that starts in this part ends in the text, with the character
      // behind it. The pattern is as long as the match or longer.
      final text = buffer.substring(
        textStart,
        math.min(partEnd + searcher.patternLength, end),
      );
      var next = partEnd;
      for (final match in parts.matchesIn(text, partStart - textStart)) {
        final matchStart = textStart + match.start;
        if (matchStart >= partEnd) {
          break;
        }
        next = math.max(next, textStart + match.end);
        if ((wordSeparators == null ||
                isValidMatch(
                  wordSeparators,
                  text,
                  match.start,
                  match.end - match.start,
                )) &&
            add(match, matchStart)) {
          return;
        }
      }
      partStart = next;
    }
  }

  /// Finds matches that do not go over the end of a line.
  List<FindMatch> findMatchesLineByLine(
    Range searchRange,
    SearchData searchData, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    final result = <FindMatch>[];
    final searcher = Searcher(searchData.wordSeparators, searchData.regex);

    var startPosition = _nodeAtPosition(
      searchRange.startLineNumber,
      searchRange.startColumn,
    );
    final endPosition = _nodeAtPosition(
      searchRange.endLineNumber,
      searchRange.endColumn,
    );
    if (startPosition == null || endPosition == null) {
      return result;
    }

    var startLineNumber = searchRange.startLineNumber;
    var start = _positionInBuffer(startPosition.node, startPosition.remainder);
    final end = _positionInBuffer(endPosition.node, endPosition.remainder);

    int startColumn() => startLineNumber == searchRange.startLineNumber
        ? searchRange.startColumn
        : 1;

    void findInNode(TreeNode node, BufferCursor end) => _findMatchesInNode(
      node,
      searcher,
      startLineNumber: startLineNumber,
      startColumn: startColumn(),
      startCursor: start,
      endCursor: end,
      captureMatches: captureMatches,
      limitResultCount: limitResultCount,
      result: result,
    );

    void findInLine() {
      final line = getLineContent(startLineNumber);
      final lineStart = math.min(startColumn() - 1, line.length);
      final lineEnd = startLineNumber == searchRange.endLineNumber
          ? (searchRange.endColumn - 1).clamp(lineStart, line.length)
          : line.length;
      // For a plain text what is before does not matter, unless the range
      // divides a character. A copy of a long line takes longer than to find a
      // match that is near.
      final isCopied =
          lineEnd < line.length ||
          searchData.wordSeparators != null ||
          !searcher.isPlainText ||
          lineStart < line.length && isLowSurrogate(line.codeUnitAt(lineStart));
      _findMatchesInLine(
        searchData,
        searcher,
        isCopied ? line.substring(lineStart, lineEnd) : line,
        startLineNumber,
        isCopied ? startColumn() - 1 : 0,
        start: isCopied ? 0 : lineStart,
        captureMatches: captureMatches,
        limitResultCount: limitResultCount,
        result: result,
      );
    }

    if (startPosition.node == endPosition.node) {
      findInNode(endPosition.node, end);
      return result;
    }

    var currentNode = startPosition.node;
    while (currentNode != endPosition.node) {
      final buffer = _bufferOf(currentNode);
      final lineBreakCount = _lineFeedCount(
        buffer,
        start,
        currentNode.piece.end,
      );

      if (lineBreakCount >= 1) {
        // last line break position
        final nextLineStartOffset =
            buffer.lineStarts[start.line + lineBreakCount];
        findInNode(
          currentNode,
          _positionInBuffer(
            currentNode,
            nextLineStartOffset - buffer.offsetAt(currentNode.piece.start),
          ),
        );
        if (result.length >= limitResultCount) {
          return result;
        }
        startLineNumber += lineBreakCount;
      }

      // search for the remaining content
      findInLine();
      if (startLineNumber == searchRange.endLineNumber ||
          result.length >= limitResultCount) {
        return result;
      }

      startLineNumber++;
      startPosition = _nodeAtPosition(startLineNumber, 1)!;
      currentNode = startPosition.node;
      start = _positionInBuffer(currentNode, startPosition.remainder);
    }

    if (startLineNumber == searchRange.endLineNumber) {
      findInLine();
    } else {
      findInNode(endPosition.node, end);
    }
    return result;
  }

  void _findMatchesInLine(
    SearchData searchData,
    Searcher searcher,
    String text,
    int lineNumber,
    int deltaOffset, {
    required int start,
    required bool captureMatches,
    required int limitResultCount,
    required List<FindMatch> result,
  }) {
    Range rangeOf(int start, int end) => Range(
      lineNumber,
      start + 1 + deltaOffset,
      lineNumber,
      end + 1 + deltaOffset,
    );

    if (searchData.simpleSearch case final searchString?
        when !captureMatches && searchString.isNotEmpty) {
      final wordSeparators = searchData.wordSeparators;
      final searchLength = searchString.length;
      for (
        var index = text.indexOf(searchString, start);
        index != -1;
        index = text.indexOf(searchString, index + searchLength)
      ) {
        if (wordSeparators == null ||
            isValidMatch(wordSeparators, text, index, searchLength)) {
          result.add(FindMatch(rangeOf(index, index + searchLength), null));
          if (result.length >= limitResultCount) {
            return;
          }
        }
      }
      return;
    }

    for (final match in searcher.matchesIn(text, start)) {
      result.add(
        createFindMatch(
          rangeOf(match.start, match.end),
          match,
          captureMatches: captureMatches,
        ),
      );
      if (result.length >= limitResultCount) {
        return;
      }
    }
  }

  // #endregion

  // #region Piece Table

  /// Inserts [value] at [offset]. [eolNormalized] says that each line ending of
  /// [value] is [eol].
  void insert(int offset, String value, {bool eolNormalized = false}) {
    _eolNormalized = _eolNormalized && eolNormalized;
    _forgetLastVisitedLine();

    if (_tree.isEmpty) {
      // insert new node
      TreeNode? node;
      for (final piece in _createNewPieces(value)) {
        node = _tree.insertRight(node, piece);
      }
    } else {
      final _NodePosition(:node, :remainder) = _nodeAt(offset);
      final piece = node.piece;
      final nodeStartOffset = offset - remainder;
      final nodeEndOffset = nodeStartOffset + piece.length;
      if (piece.bufferIndex == 0 &&
          piece.end.line == _lastChangeBufferPos.line &&
          piece.end.column == _lastChangeBufferPos.column &&
          nodeEndOffset == offset &&
          value.length < _kAverageBufferSize) {
        // changed buffer
        _appendToNode(node, value);
      } else if (nodeStartOffset == offset) {
        _insertContentToNodeLeft(value, node);
        _validateSearchCache(offset);
      } else if (nodeEndOffset > offset) {
        _insertContentIntoNode(value, node, remainder);
      } else {
        _insertContentToNodeRight(value, node);
      }
    }

    // todo, this is too brutal. Total line feed count should be updated the
    // same way as lineFeedsLeft.
    _computeBufferMetadata();
  }

  /// Deletes [count] code units from [offset] on.
  void delete(int offset, int count) {
    _forgetLastVisitedLine();

    if (count <= 0 || _tree.isEmpty) {
      return;
    }

    final startPosition = _nodeAt(offset);
    final endPosition = _nodeAt(offset + count);
    final startNode = startPosition.node;
    final endNode = endPosition.node;
    final startSplit = _positionInBuffer(startNode, startPosition.remainder);
    final endSplit = _positionInBuffer(endNode, endPosition.remainder);

    if (startNode == endNode) {
      if (startPosition.remainder == 0) {
        if (count == startNode.piece.length) {
          // delete node
          final next = startNode.next;
          _tree.delete(startNode);
          _validateCrlfWithPrevNode(next);
        } else {
          _deleteNodeHead(startNode, endSplit);
          _validateSearchCache(offset);
          _validateCrlfWithPrevNode(startNode);
        }
      } else if (endPosition.remainder == startNode.piece.length) {
        _deleteNodeTail(startNode, startSplit);
        _validateCrlfWithNextNode(startNode);
      } else {
        // delete content in the middle, this node will be splitted to nodes
        _shrinkNode(startNode, startSplit, endSplit);
      }
      _computeBufferMetadata();
      return;
    }

    _deleteNodeTail(startNode, startSplit);
    _validateSearchCache(offset);
    // update last touched node
    _deleteNodeHead(endNode, endSplit);

    final startIsEmpty = startNode.piece.length == 0;
    final nodesToDelete = [
      if (startIsEmpty) startNode,
      if (endNode.piece.length == 0) endNode,
      // delete nodes in between
      for (
        var node = startNode.next;
        node != kSentinel && node != endNode;
        node = node.next
      )
        node,
    ];

    final prev = startIsEmpty ? startNode.prev : startNode;
    nodesToDelete.forEach(_tree.delete);
    _validateCrlfWithNextNode(prev);
    _computeBufferMetadata();
  }

  /// Inserts [value] at the offset [remainder] in [node], which splits it.
  void _insertContentIntoNode(String value, TreeNode node, int remainder) {
    final piece = node.piece;
    final insertPosition = _positionInBuffer(node, remainder);

    var right = _pieceBetween(piece.bufferIndex, insertPosition, piece.end);
    if (_shouldCheckCrlf &&
        _endsWithCr(value) &&
        _nodeCodeUnitAt(node, remainder) == CharCode.lineFeed) {
      right = _withoutFirstLineFeed(right);
      value += '\n';
    }

    // reuse node for content before insertion point.
    var end = insertPosition;
    if (_shouldCheckCrlf &&
        _startsWithLf(value) &&
        _nodeCodeUnitAt(node, remainder - 1) == CharCode.carriageReturn) {
      end = _positionInBuffer(node, remainder - 1);
      value = '\r$value';
    }
    _deleteNodeTail(node, end);

    final newPieces = _createNewPieces(value);
    if (right.length > 0) {
      _tree.insertRight(node, right);
    }

    var last = node;
    for (final newPiece in newPieces) {
      last = _tree.insertRight(last, newPiece);
    }
    if (node.piece.length == 0) {
      _tree.delete(node);
    }
  }

  void _insertContentToNodeLeft(String value, TreeNode node) {
    // we are inserting content to the beginning of node
    final movesLineFeed =
        _shouldCheckCrlf && _endsWithCr(value) && _nodeStartsWithLf(node);
    if (movesLineFeed) {
      // move `\n` to new node.
      _deleteFirstLineFeed(node);
      value += '\n';
    }

    var newNode = node;
    for (final piece in _createNewPieces(value).reversed) {
      newNode = _tree.insertLeft(newNode, piece);
    }
    _validateCrlfWithPrevNode(newNode);
    if (movesLineFeed && node.piece.length == 0) {
      _tree.delete(node);
    }
  }

  void _insertContentToNodeRight(String value, TreeNode node) {
    // we are inserting to the right of this node.
    if (_adjustCarriageReturnFromNext(value, node)) {
      // move \n to the new node.
      value += '\n';
    }

    final newPieces = _createNewPieces(value);
    final newNode = _tree.insertRight(node, newPieces.first);
    var last = newNode;
    for (final piece in newPieces.skip(1)) {
      last = _tree.insertRight(last, piece);
    }

    _validateCrlfWithPrevNode(newNode);
  }

  /// Returns the place of the offset [remainder] in [node] in its buffer. It is
  /// not before [fromLine] of the buffer, and is found faster if it is near.
  BufferCursor _positionInBuffer(
    TreeNode node,
    int remainder, {
    int? fromLine,
  }) {
    final piece = node.piece;
    final buffer = _bufferOf(node);
    final offset = buffer.offsetAt(piece.start) + remainder;

    // binary search offset between startOffset and endOffset
    var low = piece.start.line;
    var high = piece.end.line;
    if (fromLine != null) {
      low = fromLine;
      var step = 1;
      while (low + step <= high && offset >= buffer.lineStarts[low + step]) {
        low += step;
        step *= 2;
      }
      high = math.min(high, low + step - 1);
    }
    int mid;
    int midStart;
    do {
      mid = low + (high - low) ~/ 2;
      midStart = buffer.lineStarts[mid];

      if (mid == high) {
        break;
      }
      if (offset < midStart) {
        high = mid - 1;
      } else if (offset >= buffer.lineStarts[mid + 1]) {
        low = mid + 1;
      } else {
        break;
      }
    } while (low <= high);

    return BufferCursor(mid, offset - midStart);
  }

  /// Returns the number of line endings between two places in [buffer].
  static int _lineFeedCount(
    _Buffer buffer,
    BufferCursor start,
    BufferCursor end,
  ) {
    final count = end.line - start.line;
    // we don't need to worry about start: abc\r|\n, or abc|\r, or abc|\n, or
    // abc|\r\n doesn't change the fact that, there is one line break after
    // start. now let's take care of end: abc\r|\n, if end is in between \r and
    // \n, we need to add line feed count by 1
    if (end.column == 0) {
      return count;
    }

    if (end.line == buffer.lineCount - 1) {
      // it means, there is no \n after end, otherwise, there will be one more
      // line start.
      return count;
    }

    final endOffset = buffer.offsetAt(end);
    if (buffer.lineStarts[end.line + 1] > endOffset + 1) {
      // there are more than 1 character after end, which means it can't be \n
      return count;
    }
    // endOffset + 1 == buffer.lineStarts[end.line + 1]
    // character at endOffset is \n, so we check the character before first
    // if character at endOffset is \r, end.column is 0 and we can't get here.
    return buffer.codeUnitAt(endOffset - 1) == CharCode.carriageReturn
        ? count + 1
        : count;
  }

  /// Returns the piece between two places in a buffer.
  Piece _pieceBetween(int bufferIndex, BufferCursor start, BufferCursor end) {
    final buffer = _buffers[bufferIndex];
    return Piece(
      bufferIndex,
      start,
      end,
      lineFeedCount: _lineFeedCount(buffer, start, end),
      length: buffer.offsetAt(end) - buffer.offsetAt(start),
    );
  }

  /// Returns [piece], which starts with `\n`, without that.
  Piece _withoutFirstLineFeed(Piece piece) {
    final start = BufferCursor(piece.start.line + 1, 0);
    return Piece(
      piece.bufferIndex,
      start,
      piece.end,
      lineFeedCount: _lineFeedCount(
        _buffers[piece.bufferIndex],
        start,
        piece.end,
      ),
      length: piece.length - 1,
    );
  }

  /// Puts [text] into the buffers.
  List<Piece> _createNewPieces(String text) {
    if (text.length > _kAverageBufferSize) {
      // the content is large, operations like substring, charCode becomes slow
      // so here we split it into smaller chunks, just like what we did for
      // CR/LF normalization
      final newPieces = <Piece>[];
      for (var start = 0; start < text.length;) {
        var end = text.length;
        if (end - start > _kAverageBufferSize) {
          end = start + _kAverageBufferSize;
          final lastChar = text.codeUnitAt(end - 1);
          if (lastChar == CharCode.carriageReturn ||
              isHighSurrogate(lastChar)) {
            // last character is \r or a high surrogate => keep it back
            end--;
          }
        }
        final chunk = TextChunk.of(text.substring(start, end));
        newPieces.add(chunk._piece(_buffers.length));
        _buffers.add(chunk);
        start = end;
      }
      return newPieces;
    }

    final buffer = _changeBuffer;
    if (buffer.length > 0 &&
        buffer.lastLineStart == buffer.length &&
        _startsWithLf(text) &&
        buffer.codeUnitAt(buffer.length - 1) == CharCode.carriageReturn) {
      // Keeps the \r before from ending a line together with this \n.
      buffer.add('_');
      _lastChangeBufferPos = BufferCursor(
        _lastChangeBufferPos.line,
        _lastChangeBufferPos.column + 1,
      );
    }

    final start = _lastChangeBufferPos;
    buffer.add(text);
    final end = _lastChangeBufferPos = _changeBufferEnd;
    return [_pieceBetween(0, start, end)];
  }

  BufferCursor get _changeBufferEnd {
    final buffer = _changeBuffer;
    return BufferCursor(
      buffer.lineCount - 1,
      buffer.length - buffer.lastLineStart,
    );
  }

  /// Returns the whole text.
  String getLinesRawContent() {
    final result = StringBuffer();
    for (final node in _tree.nodes) {
      result.write(_nodeContent(node));
    }
    return result.toString();
  }

  /// Returns a line with its ending, without the last [endOffset] characters.
  String getLineRawContent(int lineNumber, [int endOffset = 0]) {
    var x = _tree.root;
    // The place of the line in the piece of x, from 0.
    var index = 0;
    if (_searchCache case _CacheEntry(:final node, :final nodeStartLineNumber?)
        when nodeStartLineNumber < lineNumber &&
            nodeStartLineNumber + node.piece.lineFeedCount >= lineNumber) {
      x = node;
      index = lineNumber - nodeStartLineNumber;
      if (index != x.piece.lineFeedCount) {
        return _lineInNode(x, index, endOffset);
      }
    } else {
      var nodeStartOffset = 0;
      final originalLineNumber = lineNumber;
      while (x != kSentinel) {
        index = lineNumber - 1 - x.lineFeedsLeft;
        if (x.left != kSentinel && index <= 0) {
          x = x.left;
        } else if (x.piece.lineFeedCount > index) {
          nodeStartOffset += x.sizeLeft;
          _searchCache = _CacheEntry(
            x,
            nodeStartOffset,
            originalLineNumber - index,
          );
          return _lineInNode(x, index, endOffset);
        } else if (x.piece.lineFeedCount == index) {
          break;
        } else {
          lineNumber -= x.lineFeedsLeft + x.piece.lineFeedCount;
          nodeStartOffset += x.sizeLeft + x.piece.length;
          x = x.right;
        }
      }
    }

    // The line goes on after this piece.
    final result = StringBuffer();
    _writeLinePart(result, x, index - 1, index, 0);
    // search in order, to find the node contains end column
    for (x = x.next; x != kSentinel; x = x.next) {
      if (x.piece.lineFeedCount > 0) {
        _writeLinePart(result, x, -1, 0, endOffset);
        break;
      }
      _writeLinePart(result, x, -1, 0, 0);
    }
    return result.toString();
  }

  /// Adds the text of [node] between two line endings, see [_lineEndIn], to
  /// [result], without the last [endOffset] characters.
  void _writeLinePart(
    StringBuffer result,
    TreeNode node,
    int firstIndex,
    int lastIndex,
    int endOffset,
  ) {
    final buffer = _bufferOf(node);
    _lineBlocks.write(
      result,
      buffer,
      _lineEndIn(buffer, node.piece, firstIndex),
      _lineEndIn(buffer, node.piece, lastIndex) - endOffset,
    );
  }

  void _computeBufferMetadata() {
    final (:size, :lineFeeds) = _tree.measure();
    _length = size;
    _lineCount = lineFeeds + 1;
    _validateSearchCache(size);
  }

  /// Forgets the last node if it was deleted or starts at or after [offset].
  void _validateSearchCache(int offset) {
    if (_searchCache case final entry?
        when entry.node.isDetached || entry.nodeStartOffset >= offset) {
      _searchCache = null;
    }
  }

  // #region node operations

  /// Returns the line, counted from the start of [node], and the column of an
  /// offset in it.
  ({int index, int remainder}) _indexOf(TreeNode node, int offset) {
    final piece = node.piece;
    final position = _positionInBuffer(node, offset);
    final lineCount = position.line - piece.start.line;

    final buffer = _bufferOf(node);
    if (buffer.offsetAt(piece.end) - buffer.offsetAt(piece.start) == offset) {
      // we are checking the end of this node, so a CRLF check is necessary.
      final realLineCount = _lineFeedCount(buffer, piece.start, position);
      if (realLineCount != lineCount) {
        // aha yes, CRLF
        return (index: realLineCount, remainder: 0);
      }
    }

    return (index: lineCount, remainder: position.column);
  }

  /// Returns the offset in [node] after [index] + 1 line endings, or its end.
  int _accumulatedValue(TreeNode node, int index) {
    final piece = node.piece;
    final buffer = _bufferOf(node);
    return _lineEndIn(buffer, piece, index) - buffer.offsetAt(piece.start);
  }

  /// Returns the offset in [buffer] after [index] + 1 line endings of [piece],
  /// or its end. For a negative [index] it is the start of [piece].
  static int _lineEndIn(_Buffer buffer, Piece piece, int index) {
    if (index < 0) {
      return buffer.offsetAt(piece.start);
    }
    final line = piece.start.line + index + 1;
    return line > piece.end.line
        ? buffer.offsetAt(piece.end)
        : buffer.lineStarts[line];
  }

  /// Returns a line that ends in [node], from the one with the [index] 0 on,
  /// without its last [endOffset] characters.
  String _lineInNode(TreeNode node, int index, int endOffset) {
    final piece = node.piece;
    final buffer = _bufferOf(node);
    return buffer.substring(
      _lineEndIn(buffer, piece, index - 1),
      _lineEndIn(buffer, piece, index) - endOffset,
    );
  }

  /// Gives [node] another part of its buffer, which may be empty.
  void _replacePiece(TreeNode node, Piece piece) {
    final old = node.piece;
    node.piece = piece;
    _tree.updateMetadata(
      node,
      piece.length - old.length,
      piece.lineFeedCount - old.lineFeedCount,
    );
  }

  void _deleteNodeTail(TreeNode node, BufferCursor end) => _replacePiece(
    node,
    _pieceBetween(node.piece.bufferIndex, node.piece.start, end),
  );

  void _deleteNodeHead(TreeNode node, BufferCursor start) => _replacePiece(
    node,
    _pieceBetween(node.piece.bufferIndex, start, node.piece.end),
  );

  /// Deletes the text of [node] between two places in its buffer.
  void _shrinkNode(TreeNode node, BufferCursor start, BufferCursor end) {
    final piece = node.piece;
    _deleteNodeTail(node, start);
    final newNode = _tree.insertRight(
      node,
      _pieceBetween(piece.bufferIndex, end, piece.end),
    );
    _validateCrlfWithPrevNode(newNode);
  }

  /// Adds [value] to [node], which ends where the change buffer does.
  void _appendToNode(TreeNode node, String value) {
    if (_adjustCarriageReturnFromNext(value, node)) {
      value += '\n';
    }

    if (_shouldCheckCrlf && _startsWithLf(value) && _nodeEndsWithCr(node)) {
      // The \r no longer ends a line on its own.
      _changeBuffer.removeLastLineStart();
    }
    _changeBuffer.add(value);

    final end = _lastChangeBufferPos = _changeBufferEnd;
    _replacePiece(node, _pieceBetween(0, node.piece.start, end));
  }

  /// Returns the node with the text before [offset], or the first one.
  _NodePosition _nodeAt(int offset) {
    if (_searchCache case final entry? when entry.containsOffset(offset)) {
      return _NodePosition(entry.node, offset - entry.nodeStartOffset);
    }

    var nodeStartOffset = 0;
    var x = _tree.root;
    while (x != kSentinel) {
      if (x.sizeLeft > offset) {
        x = x.left;
      } else if (x.sizeLeft + x.piece.length >= offset) {
        nodeStartOffset += x.sizeLeft;
        _searchCache = _CacheEntry(x, nodeStartOffset);
        return _NodePosition(x, offset - x.sizeLeft);
      } else {
        offset -= x.sizeLeft + x.piece.length;
        nodeStartOffset += x.sizeLeft + x.piece.length;
        x = x.right;
      }
    }

    throw RangeError('The offset is after the end of the text');
  }

  /// Returns the node with a position, or null if that is after the end.
  _NodePosition? _nodeAtPosition(int lineNumber, int column) {
    final position = (lineNumber, column);
    var x = _tree.root;
    while (x != kSentinel) {
      final index = lineNumber - 1 - x.lineFeedsLeft;
      if (x.left != kSentinel && index <= 0) {
        x = x.left;
      } else if (x.piece.lineFeedCount > index) {
        final remainder = _accumulatedValue(x, index - 1) + column - 1;
        return _NodePosition(
          x,
          math.min(remainder, _accumulatedValue(x, index)),
        );
      } else if (x.piece.lineFeedCount == index) {
        final lineStart = _accumulatedValue(x, index - 1);
        if (lineStart + column - 1 <= x.piece.length) {
          return _NodePosition(x, lineStart + column - 1);
        }
        column -= x.piece.length - lineStart;
        break;
      } else {
        lineNumber -= x.lineFeedsLeft + x.piece.lineFeedCount;
        x = x.right;
      }
    }

    // search in order, to find the node contains the column
    var steps = 0;
    for (x = x.next; x != kSentinel; x = x.next) {
      if (++steps > _maxSteps) {
        final (lineNumber, column) = position;
        final offset = getOffsetAt(lineNumber, column);
        final end = _lineEndOffset(lineNumber);
        return offset > end && lineNumber == lineCount
            ? null
            : _nodeBefore(math.min(offset, end));
      }
      if (x.piece.lineFeedCount > 0) {
        return _NodePosition(x, math.min(column - 1, _accumulatedValue(x, 0)));
      }
      if (x.piece.length >= column - 1) {
        return _NodePosition(x, column - 1);
      }
      column -= x.piece.length;
    }

    return null;
  }

  /// A line of a few pieces is walked through. One of thousands, as with many cursors in
  /// it, would take long with each position.
  static const _maxSteps = 16;

  /// The offset behind a line and its ending.
  int _lineEndOffset(int lineNumber) =>
      lineNumber == lineCount ? length : getOffsetAt(lineNumber + 1, 1);

  /// Returns the node with the character before [offset], which is greater than 0.
  _NodePosition _nodeBefore(int offset) {
    var x = _tree.root;
    while (true) {
      if (offset <= x.sizeLeft) {
        x = x.left;
        continue;
      }
      offset -= x.sizeLeft;
      if (offset <= x.piece.length) return _NodePosition(x, offset);
      offset -= x.piece.length;
      x = x.right;
    }
  }

  /// Returns the code unit at an offset in [node], or -1 if it has no line
  /// ending.
  int _nodeCodeUnitAt(TreeNode node, int offset) {
    if (node.piece.lineFeedCount < 1) {
      return -1;
    }
    final buffer = _bufferOf(node);
    return buffer.codeUnitAt(buffer.offsetAt(node.piece.start) + offset);
  }

  String _nodeContent(TreeNode node) => node.piece._textIn(_buffers);

  // #endregion

  // #region CRLF

  /// Whether a `\r` and a `\n` can meet when the text changes.
  bool get _shouldCheckCrlf => !(_eolNormalized && _eol == '\n');

  static bool _startsWithLf(String text) =>
      text.isNotEmpty && text.codeUnitAt(0) == CharCode.lineFeed;

  bool _nodeStartsWithLf(TreeNode node) =>
      _nodeCodeUnitAt(node, 0) == CharCode.lineFeed;

  static bool _endsWithCr(String text) =>
      text.isNotEmpty &&
      text.codeUnitAt(text.length - 1) == CharCode.carriageReturn;

  bool _nodeEndsWithCr(TreeNode node) =>
      _nodeCodeUnitAt(node, node.piece.length - 1) == CharCode.carriageReturn;

  void _validateCrlfWithPrevNode(TreeNode nextNode) {
    if (_shouldCheckCrlf && _nodeStartsWithLf(nextNode)) {
      final node = nextNode.prev;
      if (_nodeEndsWithCr(node)) {
        _fixCrlf(node, nextNode);
      }
    }
  }

  void _validateCrlfWithNextNode(TreeNode node) {
    if (_shouldCheckCrlf && _nodeEndsWithCr(node)) {
      final nextNode = node.next;
      if (_nodeStartsWithLf(nextNode)) {
        _fixCrlf(node, nextNode);
      }
    }
  }

  /// Moves the `\r` at the end of [prev] and the `\n` at the start of [next]
  /// into a node of their own, so that they end one line.
  void _fixCrlf(TreeNode prev, TreeNode next) {
    // update node
    final piece = prev.piece;
    final buffer = _bufferOf(prev);
    final end = piece.end;
    final newEnd = end.column == 0
        // it means, last line ends with \r, not \r\n
        ? BufferCursor(
            end.line - 1,
            buffer.lineStarts[end.line] - buffer.lineStarts[end.line - 1] - 1,
          )
        // \r\n
        : BufferCursor(end.line, end.column - 1);
    _replacePiece(
      prev,
      Piece(
        piece.bufferIndex,
        piece.start,
        newEnd,
        lineFeedCount: piece.lineFeedCount - 1,
        length: piece.length - 1,
      ),
    );

    // update nextNode
    _deleteFirstLineFeed(next);

    // create new piece which contains \r\n
    _tree.insertRight(prev, _createNewPieces('\r\n').single);

    // delete empty nodes
    for (final node in [prev, next]) {
      if (node.piece.length == 0) {
        _tree.delete(node);
      }
    }
  }

  void _deleteFirstLineFeed(TreeNode node) =>
      _replacePiece(node, _withoutFirstLineFeed(node.piece));

  /// When [value], which comes after [node], ends with `\r` and the next node
  /// starts with `\n`, deletes that and returns true.
  bool _adjustCarriageReturnFromNext(String value, TreeNode node) {
    if (!_shouldCheckCrlf || !_endsWithCr(value)) {
      return false;
    }
    final nextNode = node.next;
    if (!_nodeStartsWithLf(nextNode)) {
      return false;
    }
    // move `\n` forward
    if (nextNode.piece.length == 1) {
      _tree.delete(nextNode);
    } else {
      _deleteFirstLineFeed(nextNode);
    }
    return true;
  }

  // #endregion

  // #endregion
}
