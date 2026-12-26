import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The tokens of lines, one after the other in blocks of numbers.
///
/// Not in upstream, which has a buffer for each line. V8 takes 96 bytes for a
/// buffer and 104 more for the list on it, which is more than the tokens of most
/// lines need. Here a line only needs its place, a number.
///
/// Tokens that somebody has got never change, because a view compares those of
/// its last picture with the new ones: see [giveOut]. The next tokens of such a
/// line are written behind all others. What a line does not need any more stays
/// as waste, until its block has no tokens in use or [move] has copied the rest.
class TokenBlocks({@visibleForTesting final int _maxBlocks = maxBlocks}) {
  /// The numbers of the blocks end before this one, so that a place is no
  /// negative number of 32 bits.
  @visibleForTesting
  static const maxBlocks = 1 << (31 - _indexBits);

  /// The most numbers in a block that several lines share: 64 KB.
  @visibleForTesting
  static const maxBlockLength = 1 << _indexBits;

  static const _indexBits = 14;
  static const _indexMask = maxBlockLength - 1;

  /// The blocks by their numbers. The first is empty and never goes, so that
  /// each place is at least [maxBlockLength].
  final _blocks = [_noBlock];
  static final _noBlock = Uint32List(0);

  /// How many numbers of each block are in use.
  final _used = [1];

  /// The numbers of the blocks that are gone.
  final _free = <int>[];

  /// The block that gets the next tokens, and where in it.
  int _current = 0;
  int _end = 0;

  /// How many numbers are in use in all blocks.
  int _usedLength = 0;

  /// How many are not, without the current block.
  int _waste = 0;

  /// The lengths of all blocks.
  @visibleForTesting
  Iterable<int> get debugLengths => _blocks.map((block) => block.length);

  /// The list with the tokens at [place], the end offset and the metadata of
  /// each in turn from [startOf] on.
  Uint32List blockOf(int place) => _blocks[place >>> _indexBits];

  /// Where in [blockOf] the tokens at [place] start.
  int startOf(int place) => (place & _indexMask) + 1;

  /// The number of tokens at [place].
  int countOf(int place) => _headerOf(place) >>> 1;

  /// Twice the number of tokens, and 1 more when somebody has got them.
  int _headerOf(int place) => blockOf(place)[place & _indexMask];

  /// Says that somebody gets the tokens at [place], which must not change from
  /// now on.
  void giveOut(int place) => blockOf(place)[place & _indexMask] |= 1;

  /// Whether nobody has got the tokens at [place], so that they can change.
  bool canChange(int place) => _headerOf(place) & 1 == 0;

  /// Copies the [count] tokens that start at [start] in [tokens] behind all
  /// others, and returns their place.
  int add(Uint32List tokens, int start, int count) {
    final place = allocate(count);
    copy(place, 0, tokens, start, count);
    return place;
  }

  /// Copies the [count] tokens that start at [start] in [tokens] over those at
  /// [place] from the token [index] on.
  void copy(int place, int index, Uint32List tokens, int start, int count) {
    final block = blockOf(place);
    // Not with setRange, for which dart2js makes a view of the list each time.
    var to = startOf(place) + (index << 1);
    final end = start + (count << 1);
    for (var from = start; from < end; from++) {
      block[to++] = tokens[from];
    }
  }

  /// Makes room for [count] tokens, and returns their place. It is at least
  /// [maxBlockLength].
  int allocate(int count) {
    final length = (count << 1) + 1;
    var number = _current;
    var index = _end;
    if (index + length <= _blocks[number].length) {
      _end += length;
    } else {
      // Half as much as there is already, so that a small file stays small.
      final blockLength = (_usedLength >> 1).clamp(64, maxBlockLength);
      index = 0;
      if (length > math.max(32, blockLength >> 3)) {
        // A block of its own, so that little room is left at the end of others.
        number = _addBlock(length);
      } else {
        number = _addBlock(blockLength);
        final last = _current;
        _current = number;
        _end = length;
        if (last != 0) {
          _waste += _blocks[last].length - _used[last];
          _dropIfUnused(last);
        }
      }
    }
    _blocks[number][index] = count << 1;
    _used[number] += length;
    _usedLength += length;
    return number << _indexBits | index;
  }

  int _addBlock(int length) {
    final block = Uint32List(length);
    if (_free.isNotEmpty) {
      final number = _free.removeLast();
      _blocks[number] = block;
      return number;
    }
    if (_blocks.length == _maxBlocks) {
      throw StateError('Too many tokens');
    }
    _blocks.add(block);
    _used.add(0);
    return _blocks.length - 1;
  }

  /// Lets go of the tokens at [place].
  void free(int place) =>
      _release(place >>> _indexBits, (countOf(place) << 1) + 1);

  /// Lets go of the tokens at [place], which can change, after the first
  /// [count], of which there is at least one.
  void shorten(int place, int count) {
    final length = (countOf(place) - count) << 1;
    blockOf(place)[place & _indexMask] = count << 1;
    _release(place >>> _indexBits, length);
  }

  void _release(int number, int length) {
    _used[number] -= length;
    _usedLength -= length;
    if (number != _current) {
      _waste += length;
      _dropIfUnused(number);
    }
  }

  void _dropIfUnused(int number) {
    if (_used[number] == 0) {
      _waste -= _blocks[number].length;
      _blocks[number] = _noBlock;
      _free.add(number);
    }
  }

  /// Whether to [move] tokens is worth it: more than a third is waste.
  bool get isWasteful => _waste > (_usedLength >> 1) + 1024;

  /// Whether more than a quarter of the block with [place] is waste.
  ///
  /// When all tokens in such blocks were moved, [isWasteful] is false.
  bool isSparse(int place) {
    final number = place >>> _indexBits;
    return number != _current &&
        _used[number] < _blocks[number].length - (_blocks[number].length >> 2);
  }

  /// Copies the tokens at [place] behind all others, and returns their new
  /// place.
  int move(int place) {
    final result = add(blockOf(place), startOf(place), countOf(place));
    free(place);
    return result;
  }
}
