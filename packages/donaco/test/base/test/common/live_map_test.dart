import 'package:donaco/src/base/common/live_map.dart';
import 'package:test/test.dart';

void main() {
  LiveMap<String, int> create(String keys) {
    final map = LiveMap<String, int>();
    for (final (index, key) in keys.split('').indexed) {
      map[key] = index;
    }
    return map;
  }

  /// The keys in the order of an iteration that calls [change] once, at [at].
  String visit(LiveMap<String, int> map, String at, void Function() change) {
    final visited = StringBuffer();
    var isChanged = false;
    for (final key in map.keys) {
      visited.write(key);
      if (key == at && !isChanged) {
        isChanged = true;
        change();
      }
    }
    return '$visited';
  }

  test('keeps the order in which the keys came', () {
    final map = create('abc');
    map['a'] = 5;
    expect(map.keys, ['a', 'b', 'c']);
    expect(map.values, [5, 1, 2]);
    expect(
      [for (final MapEntry(:key, :value) in map.entries) '$key$value'],
      ['a5', 'b1', 'c2'],
    );
    expect([map.length, map['a'], map['d']], [3, 5, null]);
    expect([map.containsKey('c'), map.containsKey('d')], [true, false]);
  });

  test('removes at the start, in the middle and at the end', () {
    for (final (key, rest) in [('a', 'bcd'), ('b', 'acd'), ('c', 'abd')]) {
      final map = create('abc');
      expect(map.remove(key), 'abc'.indexOf(key));
      expect(map.remove(key), isNull);
      map['d'] = 3;
      expect(map.keys.join(), rest);
      expect(map.length, 3);
    }
  });

  test('can be used after clear', () {
    final map = create('abc')..clear();
    expect(map.keys, isEmpty);
    expect(map.length, 0);
    map['d'] = 1;
    expect(map.keys, ['d']);
  });

  test('an iteration follows the changes', () {
    var map = create('abc');
    expect(visit(map, 'a', () => map.remove('b')), 'ac');
    map = create('abc');
    expect(visit(map, 'b', () => map['d'] = 3), 'abcd');
    map = create('abc');
    // Added again, in the first case after its turn and in the second before.
    expect(
      visit(map, 'b', () {
        map.remove('a');
        map['d'] = 3;
        map['a'] = 4;
      }),
      'abcda',
    );
    map = create('abc');
    expect(
      visit(map, 'a', () {
        map.remove('b');
        map['b'] = 3;
      }),
      'acb',
    );
    // The current one and all before it are gone.
    map = create('abcd');
    expect(
      visit(map, 'c', () {
        map.remove('b');
        map.remove('c');
        map.remove('a');
      }),
      'abcd',
    );
    map = create('abc');
    expect(
      visit(map, 'b', () {
        map.clear();
        map['d'] = 1;
      }),
      'abd',
    );
  });

  test('identity tells equal keys apart', () {
    final [a, b] = [_AlwaysEqual(), _AlwaysEqual()];
    final map = LiveMap<_AlwaysEqual, int>.identity();
    map[a] = 1;
    map[b] = 2;
    expect([map[a], map[b]], [1, 2]);
  });
}

class _AlwaysEqual {
  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _AlwaysEqual;

  @override
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => 0;
}
