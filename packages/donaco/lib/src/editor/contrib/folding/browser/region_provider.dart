import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/languages.dart';
import 'folding_ranges.dart';

/// Finds the regions of one text.
abstract interface class IRegionProvider implements IDisposable {
  /// The regions of the text as it is now, or null if they are not known. It is a future
  /// only if somebody has to be waited for.
  FutureOr<FoldingRegions?> compute(CancellationToken token);
}

/// How many regions there may be, and how many were found last.
class FoldingLimit(final int Function() _limit) extends Disposable {
  int get limit => _limit();

  /// As many as were found, also those that are left out.
  int get computed => _computed;
  int _computed = 0;

  /// The limit, if more were found.
  int? get limited => _limited;
  int? _limited;

  late final _onDidChange = registerDisposable(Emitter<void>());

  /// Another number was found, or another limit holds.
  Event<void> get onDidChange => _onDidChange.event;

  /// For each answer of a provider, also if it has found the regions before. Who hears of
  /// it can change the text and ask the provider, so it is the last that one does.
  @internal
  void report(int computed) {
    final limited = computed > limit ? limit : null;
    if (computed != _computed || limited != _limited) {
      _computed = computed;
      _limited = limited;
      _onDidChange.fire(null);
    }
  }
}

/// Collects regions. If there are more than the limit, those at the lowest levels stay, and
/// of the last of these levels the first ones in the text.
class RegionCollector(
  final FoldingLimit _limit, {

  /// Regions above this level are left out when there are too many.
  required final int levels,

  /// Whether they come from the last one to the first.
  final bool isReversed = false,
}) {
  final List<int> _startLines = [];
  final List<int> _endLines = [];
  final List<int> _levels = [];
  final List<FoldingRangeKind?> _kinds = [];

  /// As many as were added.
  int get length => _levels.length;

  void add(
    int startLine,
    int endLine, {
    required int level,
    FoldingRangeKind? kind,
  }) {
    _startLines.add(startLine);
    _endLines.add(endLine);
    _levels.add(level);
    _kinds.add(kind);
  }

  /// Those that stay. Who asks tells the limit of [length].
  FoldingRegions finish() {
    final limit = _limit.limit;
    final isLimited = length > limit;
    final (:maxLevel, :count) = isLimited
        ? _findMaxLevel(limit)
        : (maxLevel: levels, count: length);

    final size = isLimited ? limit : length;
    final startLines = Uint32List(size);
    final endLines = Uint32List(size);
    final kinds = <FoldingRangeKind?>[];
    var left = limit - count;
    var k = 0;
    for (var n = 0; n < length; n++) {
      final i = isReversed ? length - 1 - n : n;
      final level = _levels[i];
      if (!isLimited || level < maxLevel || level == maxLevel && left-- > 0) {
        startLines[k] = _startLines[i];
        endLines[k++] = _endLines[i];
        kinds.add(_kinds[i]);
      }
    }
    return FoldingRegions(
      k == size ? startLines : startLines.sublist(0, k),
      k == size ? endLines : endLines.sublist(0, k),
      kinds: kinds.any((kind) => kind != null) ? kinds : null,
    );
  }

  /// The first level of which not all regions fit into the [limit], and how many are
  /// below it.
  ({int maxLevel, int count}) _findMaxLevel(int limit) {
    final counts = Uint32List(levels);
    for (final level in _levels) {
      if (level < levels) counts[level]++;
    }
    var count = 0;
    for (final (level, ofLevel) in counts.indexed) {
      if (count + ofLevel > limit) return (maxLevel: level, count: count);
      count += ofLevel;
    }
    return (maxLevel: levels, count: count);
  }
}
