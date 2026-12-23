// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/smallImmutableSet.test.ts

import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  group('Bracket Pair Colorizer - ImmutableSet', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Basic', () {
      final keys = DenseKeyProvider<String>();

      const empty = SmallImmutableSet.empty;
      final items1 = empty.add(keys.getKey('item1'));
      final items12 = items1.add(keys.getKey('item2'));
      final items2 = empty.add(keys.getKey('item2'));
      final items21 = items2.add(keys.getKey('item1'));

      final items3 = empty.add(keys.getKey('item3'));

      expect(items12.intersects(items1), true);
      expect(items12.has(keys.getKey('item1')), true);

      expect(items12.intersects(items3), false);
      expect(items12.has(keys.getKey('item3')), false);

      expect(items21 == items12, true);
      expect(items21 == items2, false);
    });

    test('Many Elements', () {
      final keys = DenseKeyProvider<String>();

      var set = SmallImmutableSet.empty;

      for (var i = 0; i < 100; i++) {
        final key = keys.getKey('item$i');
        if (i.isEven) {
          set = set.add(key);
        }
      }

      for (var i = 0; i < 100; i++) {
        expect(set.has(keys.getKey('item$i')), i.isEven);
      }
    });
  });

  group('SmallImmutableSet', () {
    /// Numbers at both ends of the words of 32 bits.
    const keys = [0, 1, 30, 31, 32, 33, 63, 64, 95, 96, 200];

    SmallImmutableSet create(Iterable<int> keys) =>
        keys.fold(.empty, (set, key) => set.add(key));

    test('is equal to a set of the same numbers', () {
      final subsets = [
        for (var i = 0; i < 1 << keys.length; i += 7)
          {
            for (final (j, key) in keys.indexed)
              if (i & (1 << j) != 0) key,
          },
      ];
      for (final (i, numbers) in subsets.indexed) {
        final set = create(numbers);
        expect([
          for (var i = 0; i < 256; i++)
            if (set.has(i)) i,
        ], numbers);
        expect(create(numbers.toList().reversed), set);
        expect(create(numbers.toList().reversed).hashCode, set.hashCode);

        final others = subsets[(i * 31 + 5) % subsets.length];
        final other = create(others);
        expect(set == other, i == (i * 31 + 5) % subsets.length);
        expect(set.merge(other), create({...numbers, ...others}));
        expect(set.intersects(other), numbers.any(others.contains));
        expect(set.intersects(set), numbers.isNotEmpty);
      }
    });

    test('sets that differ in one word are not equal', () {
      expect(create([1, 40]) == create([2, 40]), isFalse);
      expect(create([1, 40]) == create([1, 41]), isFalse);
      expect(create([1, 40]) == create([1, 40, 70]), isFalse);
      expect(create([1]) == create([1, 40]), isFalse);
      expect(create([40]) == create([72]), isFalse);
      expect(create([1]) == Object(), isFalse);
    });

    test('add and merge give a set that has all already', () {
      final set = create([1, 2]);
      expect(set.add(2), same(set));
      expect(set.merge(create([1])), same(set));
      expect(create([1]).merge(set), same(set));
      expect(set.merge(.empty), same(set));
    });

    test('does not change', () {
      final set = create([1, 40]);
      set.add(3);
      set.add(41);
      set.merge(create([5, 42]));
      expect(set, create([1, 40]));
    });
  });

  test('DenseKeyProvider', () {
    final keys = DenseKeyProvider<String>();
    expect(['a', 'b', 'a', 'c'].map(keys.getKey), [0, 1, 0, 2]);
    expect(keys.values, ['a', 'b', 'c']);
    expect(
      [for (var i = 0; i < 4; i++) keys.reverseLookup(i)],
      ['a', 'b', 'c', null],
    );
    expect(keys.reverseLookupSet(SmallImmutableSet.empty.add(2).add(0)), [
      'a',
      'c',
    ]);
  });
}
