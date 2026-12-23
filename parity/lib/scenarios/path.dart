import 'package:donaco/src/base/common/path.dart';

import '../scenario.dart';

/// Covers `normalize`, `join` and `basename` of `path.ts`, in both styles.
class PathScenario extends Scenario {
  const PathScenario();

  @override
  String get name => 'path';

  static const _parts = [
    '/', '/', '/', r'\', r'\', '.', '.', '..', '..', 'a', 'bc', '...', 'c:', //
    'C:', '1:', ':', ' ', '.a', 'b.', '\u00e9', '//', 'server', 'share',
  ];

  @override
  Object? generate(Rng rng) => [
    for (var i = rng.below(5); i > 0; i--)
      [for (var i = rng.below(8); i > 0; i--) _parts[rng.below(_parts.length)]]
          .join(),
  ];

  @override
  Object? run(Object? input) {
    final paths = (input! as List<Object?>).cast<String>();
    return [
      for (final style in PathStyle.values) ...[
        style.join(paths),
        for (final path in paths) ...[
          style.normalize(path),
          style.basename(path),
          for (final other in paths)
            // Also a suffix of the path itself
            for (final suffix in [other, path.substring(path.length ~/ 2)])
              style.basename(path, suffix),
        ],
      ],
    ];
  }
}
