import 'package:donaco/src/base/common/linked_list.dart';

import '../scenario.dart';

/// Covers `linkedList.ts`: operations on a list, some of them while something
/// iterates over it.
///
/// Elements are also removed after `clear`, `shift` or `pop` took them. For
/// that the other side repairs upstream's mark for no element before each
/// operation, because all lists share it and change it.
class LinkedListScenario extends Scenario {
  const LinkedListScenario();

  @override
  String get name => 'linkedList';

  @override
  Object? generate(Rng rng) => [
    for (var i = rng.below(24); i > 0; i--) [rng.below(12), rng.below(12)],
  ];

  @override
  Object? run(Object? input) {
    final list = LinkedList<int>();
    final log = <Object?>[];
    final removers = <int, void Function()>{};
    var next = 0;

    void apply(int action, int i) {
      switch (action) {
        case 0 || 1 || 2:
          removers[next] = list.push(next);
          next++;
        case 3 || 4:
          removers[next] = list.unshift(next);
          next++;
        case 5 || 6 || 7:
          removers[i]?.call();
        case 8:
          log.add(list.shift());
        case 9:
          log.add(list.pop());
        case 10:
          log.add(list.peek());
        case _:
          if (i < 3) list.clear();
      }
      log.add([list.length, list.isEmpty, ...list]);
    }

    final operations = (input! as List<Object?>).cast<List<Object?>>();
    final half = operations.length ~/ 2;
    for (final operation in operations.take(half)) {
      final [action, i] = operation.cast<int>();
      apply(action, i);
    }
    final rest = operations.skip(half).iterator;
    for (final element in list) {
      log.add(element);
      if (!rest.moveNext()) break;
      final [action, i] = rest.current.cast<int>();
      apply(action, i);
    }
    return log;
  }
}
