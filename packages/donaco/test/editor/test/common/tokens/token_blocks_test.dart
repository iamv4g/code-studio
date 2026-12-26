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
    expect(lengths(), [0, 256]);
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
    // 36 times 7 numbers, and 3 and 1 more.
    for (var i = 0; i < 36; i++) {
      add(3);
    }
    final place = add(1, 7);
    expect(lengths(), [0, 256]);
    expect(read(place), [7, 8]);
    blocks.allocate(0);
    expect(lengths(), [0, 256]);
    blocks.allocate(0);
    expect(lengths(), [0, 256, 256]);
  });

  test('makes a block about as long as all before it', () {
    for (var i = 0; i < 5000; i++) {
      add(10);
    }
    final all = lengths();
    expect(all.take(5), [0, 256, 256, 504, 1008]);
    expect(all.last, TokenBlocks.maxBlockLength);
    expect(all.reduce((a, b) => a + b), lessThan(105000 + 16384 + 21 * 14));
  });

  test('gives a long line a block of its own', () {
    final short = add(1, 5);
    // 32 numbers are an eighth of the block that would come next.
    final long = add(200, 9);
    expect(lengths(), [0, 256, 401]);
    expect(read(long).last, 408);
    // The one before still gets the next tokens.
    expect(add(1) - short, 3);

    blocks.free(long);
    expect(lengths(), [0, 256, 0]);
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
    // Nothing is used yet, so the next block has 256 numbers.
    expect(add(15) & (TokenBlocks.maxBlockLength - 1), 0);
    expect(lengths(), [0, 256]);
    blocks = TokenBlocks();
    add(16);
    expect(lengths(), [0, 33]);
  });

  test('lets go of a block without tokens and uses its number again', () {
    final places = [for (var i = 0; i < 36; i++) add(3)];
    add(3);
    expect(lengths(), [0, 256, 256]);
    places.forEach(blocks.free);
    expect(lengths(), [0, 0, 256]);
    add(200);
    expect(lengths(), [0, 401, 256]);
  });

  test('keeps the current block without tokens, until it is full', () {
    blocks.free(add(3));
    expect(lengths(), [0, 256]);
    for (var i = 0; i < 36; i++) {
      blocks.free(add(3));
    }
    expect(lengths(), [0, 0, 256]);
  });

  test('shortens the tokens of a line', () {
    final place = add(3, 4);
    blocks.shorten(place, 1);
    expect(read(place), [4, 5]);
    // The numbers that are left count: the block goes with them.
    final rest = [for (var i = 0; i < 36; i++) add(3)];
    rest.take(35).forEach(blocks.free);
    expect(lengths(), [0, 256, 256]);
    blocks.free(place);
    expect(lengths(), [0, 0, 256]);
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
    // 12 blocks with 36 lines of 7 numbers. The last one is the current.
    final places = [
      for (var i = 0; i < 12; i++) [for (var j = 0; j < 36; j++) add(3)],
    ];
    expect(blocks.isWasteful, isFalse);
    expect(blocks.isSparse(places.first.first), isFalse);

    // The first block has 256 numbers: 64 may be waste, of which 4 are.
    final first = places.first;
    for (var i = 0; i < 8; i++) {
      blocks.free(first.removeLast());
    }
    expect(blocks.isSparse(first.first), isFalse);
    blocks.free(first.removeLast());
    expect(blocks.isSparse(first.first), isTrue);
    expect(blocks.isSparse(places.last.first), isFalse);
    expect(blocks.isWasteful, isFalse);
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
    expect(wasted - used - 256, lessThanOrEqualTo(used ~/ 2 + 1024));

    // The tokens move behind all others, and the blocks go.
    for (final (i, place) in kept.indexed) {
      if (blocks.isSparse(place)) {
        final before = read(place);
        kept[i] = blocks.move(place);
        expect(read(kept[i]), before);
      }
    }
    expect(blocks.isWasteful, isFalse);
    expect(lengths().where((length) => length > 0).length, lessThan(3));
  });

  test('throws when a place would not fit into 32 bits', () {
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
