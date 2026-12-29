import 'char_set.dart';
import 'unicode_data.dart';

/// Which code points are equal when the case does not matter.
///
/// `String.toLowerCase` is not used: it differs from platform to platform.
abstract final class CaseFolding {
  static final Map<int, int> _simple = {
    for (final [first, count, step, delta] in _read(kSimpleFolds))
      for (var i = 0; i < count; i++)
        first + i * step: first + i * step + delta,
  };

  static final Map<int, String> _several = {
    for (final [codePoint, ...folded] in _read(kMultipleFolds))
      codePoint: String.fromCharCodes(folded),
  };

  static Iterable<List<int>> _read(String table) => [
    for (final row in table.split(','))
      [for (final number in row.split(' ')) int.parse(number)],
  ];

  /// All code points that are equal to each other, by one of them.
  static final Map<int, List<int>> _equal = () {
    final groups = <Object, List<int>>{};
    _simple.forEach((from, to) => (groups[to] ??= [to]).add(from));
    // Those that fold to the same several code points are equal, too.
    _several.forEach((from, to) => (groups[to] ??= []).add(from));
    return {
      for (final group in groups.values)
        if (group.length > 1)
          for (final codePoint in group) codePoint: group,
    };
  }();

  /// The code point that stands for all that are equal to [codePoint].
  static int fold(int codePoint) {
    if (codePoint < 0x80) {
      return codePoint >= 0x41 && codePoint <= 0x5a
          ? codePoint + 32
          : codePoint;
    }
    return _simple[codePoint] ?? codePoint;
  }

  /// The several code points that are equal to [codePoint], such as `ss` for
  /// `ß`. Null if there are none.
  static String? foldToSeveral(int codePoint) =>
      codePoint < 0xdf ? null : _several[codePoint];

  /// All code points that are equal to [codePoint], with itself.
  static CharSet equalTo(int codePoint) => switch (_equal[codePoint]) {
    final group? => CharSet([for (final c in group) (c, c)]),
    null => CharSet.single(codePoint),
  };

  /// Adds to [set] all code points that are equal to one of it.
  static CharSet close(CharSet set) {
    final added = [
      for (final MapEntry(key: codePoint, value: group) in _equal.entries)
        if (set.contains(codePoint))
          for (final other in group)
            if (!set.contains(other)) (other, other),
    ];
    return added.isEmpty ? set : set | CharSet(added);
  }

  /// The code points with which something begins that is equal to a single one.
  static final Set<int> startsSeveral = {
    for (final text in _several.values) text.runes.first,
  };

  /// What the code points of [set] that are equal to several fold to, without
  /// those of which the set has the first one.
  static Iterable<String> several(CharSet set) => {
    for (final MapEntry(:key, :value) in _several.entries)
      if (set.contains(key) && !set.contains(value.runes.first)) value,
  };
}
