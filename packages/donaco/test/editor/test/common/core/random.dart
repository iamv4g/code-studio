/// The random inputs of upstream's tests, `src/vs/editor/test/common/core/random.ts`.
///
/// Without `nextUuid`, `nextRandomValues`, `nextSingleStringEdit` and
/// `sequenceGenerator`, which no other file of upstream uses.
///
/// The same seed gives the same inputs as upstream, on the VM and on the web.
library;

import 'package:donaco/src/editor/common/core/edits/string_edit.dart';
import 'package:donaco/src/editor/common/core/edits/text_edit.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/core/text/abstract_text.dart';

const _kBasicAlphabet =
    '      abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
const _kBasicAlphabetMultiline =
    '      \n\n\nabcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
    '0123456789';

/// A Mersenne Twister.
class Random {
  new(int seed) {
    _mt[0] = seed & 0xffffffff;
    for (var i = 1; i < 624; i++) {
      final s = _mt[i - 1] ^ (_mt[i - 1] >> 30);
      final high = ((s >> 16) & 0xffff) * 0x6c078965;
      _mt[i] =
          (((high & 0xffff) << 16) + (s & 0xffff) * 0x6c078965 + i) &
          0xffffffff;
    }
  }

  final List<int> _mt = List.filled(624, 0);
  int _index = 0;

  int _nextInt() {
    if (_index == 0) {
      _generateNumbers();
    }

    var y = _mt[_index];
    y = y ^ (y >> 11);
    y = y ^ ((y << 7) & 0x9d2c5680);
    y = y ^ ((y << 15) & 0xefc60000);
    y = y ^ (y >> 18);

    _index = (_index + 1) % 624;

    return y;
  }

  void _generateNumbers() {
    for (var i = 0; i < 624; i++) {
      final y = (_mt[i] & 0x80000000) + (_mt[(i + 1) % 624] & 0x7fffffff);
      _mt[i] = _mt[(i + 397) % 624] ^ (y >> 1);
      if (y.isOdd) {
        _mt[i] = _mt[i] ^ 0x9908b0df;
      }
    }
  }

  int nextIntRange(int start, int endExclusive) {
    final range = endExclusive - start;
    return (_nextInt() / (0x100000000 / range)).floor() + start;
  }

  String nextString(int length, [String alphabet = _kBasicAlphabet]) => [
    for (var i = 0; i < length; i++) alphabet[nextIntRange(0, alphabet.length)],
  ].join();

  String nextMultiLineString(int lineCount, OffsetRange lineLengthRange) => [
    for (var i = 0; i < lineCount; i++)
      nextString(
        nextIntRange(lineLengthRange.start, lineLengthRange.endExclusive),
      ),
  ].join('\n');

  List<int> nextConsecutiveOffsets(OffsetRange range, int count) => [
    for (var i = 0; i < count; i++)
      nextIntRange(range.start, range.endExclusive),
  ]..sort();

  List<Position> nextConsecutivePositions(AbstractText source, int count) {
    final t = source.transformer;
    return [
      for (final offset in nextConsecutiveOffsets(
        OffsetRange(0, t.text.length),
        count,
      ))
        t.getPosition(offset),
    ];
  }

  Range nextRange(AbstractText source) {
    final [start, end] = nextConsecutivePositions(source, 2);
    return Range.fromPositions(start, end);
  }

  TextEdit nextTextEdit(AbstractText target, int singleTextEditCount) {
    final positions = nextConsecutivePositions(target, singleTextEditCount * 2);
    return TextEdit([
      for (var i = 0; i < singleTextEditCount; i++)
        _nextTextReplacement(positions[i * 2], positions[i * 2 + 1]),
    ]).normalize();
  }

  TextReplacement _nextTextReplacement(Position start, Position end) =>
      TextReplacement(
        Range.fromPositions(start, end),
        nextString(end.column - start.column, _kBasicAlphabetMultiline),
      );

  StringEdit nextStringEdit(
    String target,
    int singleTextEditCount, [
    String newTextAlphabet = _kBasicAlphabetMultiline,
  ]) {
    final positions = nextConsecutiveOffsets(
      OffsetRange(0, target.length),
      singleTextEditCount * 2,
    );
    return StringEdit([
      for (var i = 0; i < singleTextEditCount; i++)
        _nextStringReplacement(
          OffsetRange(positions[i * 2], positions[i * 2 + 1]),
          newTextAlphabet,
        ),
    ]).normalize();
  }

  StringReplacement _nextStringReplacement(OffsetRange range, String alphabet) {
    final newTextLen = nextIntRange(range.isEmpty ? 1 : 0, 10);
    return StringReplacement(range, nextString(newTextLen, alphabet));
  }
}
