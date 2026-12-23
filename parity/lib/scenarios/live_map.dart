import 'package:donaco/src/base/common/live_map.dart';

import '../scenario.dart';

/// Compares `live_map.dart`, which is ours, with a `Map` of JavaScript.
///
/// The operations take place while something iterates over the map, one at each
/// step.
class LiveMapScenario extends Scenario {
  const LiveMapScenario();

  @override
  String get name => 'liveMap';

  @override
  Object? generate(Rng rng) => {
    'keys': [for (var i = rng.below(6); i > 0; i--) rng.below(6)],
    'operations': [
      for (var i = rng.below(12); i > 0; i--)
        [
          for (var i = rng.below(4); i > 0; i--) [rng.below(8), rng.below(6)],
        ],
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    var value = 0;
    final map = LiveMap<int, int>();
    for (final key in input['keys']! as List<Object?>) {
      map[key! as int] = value++;
    }
    final operations = (input['operations']! as List<Object?>).iterator;
    for (final entry in map.entries) {
      log.add([entry.key, entry.value]);
      if (!operations.moveNext()) break;
      for (final operation in operations.current! as List<Object?>) {
        final [action, key] = (operation! as List<Object?>).cast<int>();
        switch (action) {
          case 0 || 1 || 2:
            log.add(map[key]);
            map.remove(key);
          case 3 || 4 || 5 || 6:
            map[key] = value++;
          case _:
            if (key < 2) map.clear();
        }
        log.add([map.length, map.containsKey(key), ...map.keys, ...map.values]);
      }
    }
    return log;
  }
}
