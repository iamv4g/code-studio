import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/src/editor/common/tokens/token_blocks.dart';
import 'package:test/test.dart';

void main() {
  late TokenBlocks blocks;
  setUp(() => blocks = TokenBlocks());

  int add(int count, [int seed = 0]) => blocks.add(
    .fromList([for (var i = 0; i < 2 * count; i++) seed + i]),
    0,
    count,
  );
  List<int> read(int place) => blocks
      .blockOf(place)
      .sublist(
        blocks.startOf(place),
        blocks.startOf(place) + 2 * blocks.countOf(place),
      );
  List<int> lengths() => blocks.debugLengths.toList();

  test('keeps the tokens that were added', () {
    final first = add(2, 10);
    final second = add(1, 20);
    expect(read(first), [10, 11, 12, 13]);
    expect(read(second), [20, 21]);
    // Both are in the first block, behind each other.
    expect(second - first, 5);
    expect(first, greaterThanOrEqualTo(TokenBlocks.maxBlockLength));
    expect(lengths(), [0, 64]);
  });

  test('adds a part of a list', () {
    final place = blocks.add(Uint32List.fromList([1, 2, 3, 4, 5, 6]), 2, 1);
    expect(read(place), [3, 4]);
    blocks.copy(place, 0, Uint32List.fromList([7, 8, 9, 10]), 2, 1);
    expect(read(place), [9, 10]);
    final joined = blocks.allocate(3);
    blocks
      ..copy(joined, 0, Uint32List.fromList([1, 2]), 0, 1)
      ..copy(joined, 1, Uint32List.fromList([3, 4, 5, 6]), 0, 2);
    expect(read(joined), [1, 2, 3, 4, 5, 6]);
  });

  test('fills a block to its end', () {
    // 8 times 7 numbers, 5, and 3 times 1.
    for (var i = 0; i < 8; i++) {
      add(3);
    }
    final place = add(2, 7);
    expect(lengths(), [0, 64]);
    expect(read(place), [7, 8, 9, 10]);
    for (var i = 0; i < 3; i++) {
      blocks.allocate(0);
    }
    expect(lengths(), [0, 64]);
    blocks.allocate(0);
    expect(lengths(), [0, 64, 64]);
  });

  test('makes a block about half as long as all before it', () {
    for (var i = 0; i < 5000; i++) {
      add(10);
    }
    final all = lengths();
    // Each has room for some lines of 21 numbers: 3, 3, 3, 4, 6, 9 and so on.
    expect(all.take(8), [0, 64, 64, 64, 94, 136, 199, 294]);
    // No more than 64 KB each.
    expect(all.last, 16384);
    expect(all.reduce(math.max), 16384);
    expect(all.reduce((a, b) => a + b), lessThan(105000 + 16384 + 21 * 20));
  });

  test('gives a long line a block of its own', () {
    final short = add(1, 5);
    final long = add(200, 9);
    expect(lengths(), [0, 64, 401]);
    expect(read(long).last, 408);
    // The one before still gets the next tokens.
    expect(add(1) - short, 3);

    blocks.free(long);
    expect(lengths(), [0, 64, 0]);
  });

  test('gives a line longer than any block one of its own', () {
    for (var i = 0; i < 5000; i++) {
      add(10);
    }
    final count = lengths().length;
    final place = add(20000, 3);
    expect(lengths().skip(count), [40001]);
    expect(read(place), [for (var i = 0; i < 40000; i++) 3 + i]);
  });

  test('a line of an eighth of a block goes into a shared one', () {
    // In a small file one of 32 numbers, although that is half of a block. The
    // number of tokens is one more.
    add(15);
    expect(lengths(), [0, 64]);
    blocks = TokenBlocks();
    add(16);
    expect(lengths(), [0, 33]);

    // 2010 numbers are in use, so that the next block has 1005.
    for (final (count, length) in [(62, 1005), (63, 127)]) {
      blocks = TokenBlocks();
      for (final part in [500, 504]) {
        blocks.allocate(part);
      }
      expect(lengths(), [0, 1001, 1009]);
      blocks.allocate(count);
      expect(lengths().last, length);
    }
  });

  test('lets go of a block without tokens and uses its number again', () {
    final places = [for (var i = 0; i < 9; i++) add(3)];
    add(3);
    expect(lengths(), [0, 64, 64]);
    places.forEach(blocks.free);
    expect(lengths(), [0, 0, 64]);
    add(200);
    expect(lengths(), [0, 401, 64]);
  });

  test('keeps the current block without tokens, until it is full', () {
    blocks.free(add(3));
    expect(lengths(), [0, 64]);
    for (var i = 0; i < 9; i++) {
      blocks.free(add(3));
    }
    expect(lengths(), [0, 0, 64]);
  });

  test('shortens the tokens of a line', () {
    final place = add(3, 4);
    blocks.shorten(place, 1);
    expect(read(place), [4, 5]);
    // The numbers that are left count: the block goes with them.
    final rest = [for (var i = 0; i < 9; i++) add(3)];
    rest.take(8).forEach(blocks.free);
    expect(lengths(), [0, 64, 64]);
    blocks.free(place);
    expect(lengths(), [0, 0, 64]);
  });

  test('says whether somebody has got the tokens', () {
    final first = add(2, 10);
    final second = add(1, 20);
    expect(blocks.canChange(first), isTrue);
    blocks
      ..giveOut(first)
      ..giveOut(first);
    expect(blocks.canChange(first), isFalse);
    expect(blocks.canChange(second), isTrue);
    // The mark changes neither the tokens nor their number.
    expect(blocks.countOf(first), 2);
    expect(read(first), [10, 11, 12, 13]);
    // Nobody has got the copy.
    final moved = blocks.move(first);
    expect(blocks.canChange(moved), isTrue);
    expect(read(moved), [10, 11, 12, 13]);
  });

  test('says when there is too much waste, and in which blocks', () {
    // The first blocks have 64 numbers, with 9 lines of 7. The third is the
    // current.
    final places = [
      for (var i = 0; i < 3; i++) [for (var j = 0; j < 9; j++) add(3)],
    ];
    expect(lengths(), [0, 64, 64, 64]);
    expect(blocks.isWasteful, isFalse);
    expect(blocks.isSparse(places.first.first), isFalse);

    // 16 numbers may be waste, and one is.
    final [first, _, last] = places;
    for (var i = 0; i < 2; i++) {
      blocks.free(first.removeLast());
    }
    expect(blocks.isSparse(first.first), isFalse);
    blocks.free(first.removeLast());
    expect(blocks.isSparse(first.first), isTrue);

    // Never the current one, which still gets tokens
    last.skip(1).forEach(blocks.free);
    expect(blocks.isSparse(last.first), isFalse);
    expect(blocks.isWasteful, isFalse);
  });

  test('has too much waste from one number more on', () {
    // A block of its own with 4001 numbers. 2016 are waste and 1985 in use.
    blocks.shorten(blocks.allocate(2000), 2000 - 1008);
    expect(blocks.isWasteful, isFalse);

    // Of 4005 numbers, 2018 are waste and 1987 in use.
    blocks = TokenBlocks();
    blocks.shorten(blocks.allocate(2002), 2002 - 1009);
    expect(blocks.isWasteful, isTrue);
  });

  test('a block is sparse from one number more on', () {
    // Of 401 numbers, 100 may be waste.
    final place = blocks.allocate(200);
    blocks.shorten(place, 150);
    expect(blocks.isSparse(place), isFalse);
    blocks.shorten(place, 149);
    expect(blocks.isSparse(place), isTrue);
  });

  test('counts the waste of all blocks but the current', () {
    // Each keeps one line of 7 numbers in use and wastes the rest.
    final kept = <int>[];
    var wasted = 0;
    while (!blocks.isWasteful) {
      final before = lengths().length;
      kept.add(add(3));
      for (var i = 0; i < 40 && lengths().length == before; i++) {
        blocks.free(add(3));
      }
      expect(lengths().length, before + 1);
      wasted = lengths().fold(0, (a, b) => a + b) - lengths().last;
      expect(kept.length, lessThan(100));
    }
    // More than half of what is in use, and 1024.
    final used = kept.length * 7;
    expect(wasted - used, greaterThan(used ~/ 2 + 1024));
    expect(wasted - used - 64, lessThanOrEqualTo(used ~/ 2 + 1024));

    // The tokens move behind all others, and the blocks go.
    for (final (i, place) in kept.indexed) {
      if (blocks.isSparse(place)) {
        final before = read(place);
        kept[i] = blocks.move(place);
        expect(read(kept[i]), before);
      }
    }
    expect(blocks.isWasteful, isFalse);
    expect(read(kept.last), hasLength(6));
    // 21 lines need 147 numbers. A block is half as long, for 10 lines.
    expect(kept, hasLength(21));
    expect(lengths().where((length) => length > 0), [73, 73, 73]);
  });

  test('throws when a place would not fit into 32 bits', () {
    expect(TokenBlocks.maxBlocks * TokenBlocks.maxBlockLength, 0x80000000);
    // The empty block has a number too.
    blocks = TokenBlocks(maxBlocks: 3);
    final place = blocks.allocate(100);
    blocks.allocate(100);
    expect(() => blocks.allocate(100), throwsStateError);
    // A number that is free again can be used.
    blocks.free(place);
    expect(blocks.allocate(100), place);
  });
}
