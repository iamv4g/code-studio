import 'package:dextmate/src/regex/char_set.dart';
import 'package:test/test.dart';

void main() {
  test('joins ranges that overlap or touch', () {
    expect('${CharSet([(4, 7), (1, 2), (3, 3), (6, 9), (11, 12)])}', '1-9 b-c');
    expect('${CharSet([(1, 9), (2, 3)])}', '1-9');
    expect('${CharSet([(0x1f, 0x2f), (0x3f, 0x3f)])}', '1f-2f 3f');
    expect('${CharSet([])}', '');
  });

  test('contains', () {
    final set = CharSet([(3, 5), (9, 9), (0x10000, 0x10002)]);
    final found = [
      for (var c = 0; c < 12; c++)
        if (set.contains(c)) c,
    ];
    expect(found, [3, 4, 5, 9]);
    expect(set.contains(0xffff), isFalse);
    expect(set.contains(0x10002), isTrue);
    expect(set.contains(0x10003), isFalse);
    expect(CharSet.empty.contains(0), isFalse);
    expect(CharSet.any.contains(kMaxCodePoint), isTrue);
  });

  /// All sets of the numbers from 0 to 5.
  Set<int> members(int bits) => {
    for (var i = 0; i < 6; i++)
      if (bits >> i & 1 != 0) i,
  };
  CharSet setOf(Set<int> members) => CharSet([for (final c in members) (c, c)]);

  test('all operations on small sets', () {
    for (var a = 0; a < 64; a++) {
      final left = members(a);
      final set = setOf(left);
      expect(~~set, set);
      expect(
        {
          for (var c = 0; c < 8; c++)
            if ((~set).contains(c)) c,
        },
        {
          for (var c = 0; c < 8; c++)
            if (!left.contains(c)) c,
        },
      );
      for (var b = 0; b < 64; b++) {
        final right = members(b);
        expect(set | setOf(right), setOf({...left, ...right}));
        expect(set & setOf(right), setOf(left.intersection(right)));
      }
      for (var first = 0; first < 7; first++) {
        for (var last = first; last < 7; last++) {
          final range = [for (var c = first; c <= last; c++) c];
          expect(set.hasAnyOf(first, last), range.any(left.contains));
          expect(set.hasAllOf(first, last), range.every(left.contains));
        }
      }
    }
  });

  test('the rest of a set goes to the end of Unicode', () {
    expect('${~CharSet.range(0, 5)}', '6-10ffff');
    expect(~CharSet.any, CharSet.empty);
    expect(~CharSet.empty, CharSet.any);
    expect('${~CharSet.range(0x100, kMaxCodePoint)}', '0-ff');
    expect('${~CharSet.range(0, kMaxCodePoint - 1)}', '10ffff');
  });

  test('a set of one code point', () {
    expect(CharSet.single(7).single, 7);
    expect(CharSet.range(7, 8).single, isNull);
    expect(CharSet([(7, 7), (9, 9)]).single, isNull);
    expect(CharSet.empty.single, isNull);
    expect(CharSet.empty.isEmpty, isTrue);
    expect(CharSet.single(0).isEmpty, isFalse);
  });

  test('equal sets have the same hash', () {
    final set = CharSet([(1, 3), (6, 7)]);
    expect(CharSet([(6, 7), (1, 2), (3, 3)]).hashCode, set.hashCode);
    expect(CharSet([(1, 3), (6, 8)]) == set, isFalse);
    expect(CharSet([(1, 3)]) == set, isFalse);
    expect(CharSet([(2, 3), (6, 7)]) == set, isFalse);
    // ignore: unrelated_type_equality_checks
    expect(set == set && set != 1, isTrue);
  });

  test('the table says the same as the set', () {
    for (final set in [
      CharSet([(0x30, 0x39), (0x7f, 0x81), (0xff, 0x101), (0x10000, 0x10005)]),
      CharSet.range(0x80, kMaxCodePoint),
      CharSet.range(0x81, kMaxCodePoint),
      CharSet.range(0x20, 0x7f),
      CharSet.single(0x80),
      CharSet([(0x41, 0x42), (0x90, 0x90)]),
    ]) {
      final table = set.table;
      expect(table.ascii, hasLength(128));
      expect(table.ascii, everyElement(lessThan(2)));
      for (var c = 0; c < 0x300; c++) {
        final isIn = c < 0x80 ? table.ascii[c] != 0 : table.hasOther(c);
        expect(isIn, set.contains(c), reason: '$c in $set');
      }
      expect(table.hasOther(0x10005), set.contains(0x10005));
      expect(table.hasOther(0x10006), set.contains(0x10006));
    }
  });
}
