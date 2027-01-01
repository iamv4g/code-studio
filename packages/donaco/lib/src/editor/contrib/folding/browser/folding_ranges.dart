import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../common/languages.dart';

/// Who says that there is a region.
enum FoldSource(final String _sign) {
  /// The indentation, or a provider of the language.
  provider(' '),

  /// The user has made it of what was selected.
  userDefined('u'),

  /// It is folded, and who found it does not find it any more.
  recovered('r'),
}

/// A region by itself: its first line can always be seen, those behind it up to
/// [endLineNumber] can be folded away.
@immutable
class const FoldRange(
  final int startLineNumber,
  final int endLineNumber, {
  final FoldingRangeKind? kind,
  final bool isCollapsed = false,
  final FoldSource source = .provider,
}) {
  @override
  bool operator ==(Object other) =>
      other is FoldRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumber == endLineNumber &&
      other.kind == kind &&
      other.isCollapsed == isCollapsed &&
      other.source == source;

  @override
  int get hashCode =>
      Object.hash(startLineNumber, endLineNumber, kind, isCollapsed, source);

  @override
  String toString() =>
      '[${source._sign}${isCollapsed ? '+' : '-'}] '
      '$startLineNumber/$endLineNumber';
}

/// The regions of a text, in the order of their first lines.
///
/// Those that [mergeWith] returns have different first lines, and each two of them lie in
/// each other or apart. The questions about what is around a line need that.
class FoldingRegions(
  final Uint32List _startLines,
  final Uint32List _endLines, {
  final List<FoldingRangeKind?>? _kinds,
}) {
  this : assert(_startLines.length == _endLines.length);

  new empty() : this(Uint32List(0), Uint32List(0));

  factory fromRanges(List<FoldRange> ranges) {
    final result = _RegionsBuilder(ranges.length);
    for (final range in ranges) {
      result.add(
        range.startLineNumber,
        range.endLineNumber,
        kind: range.kind,
        isCollapsed: range.isCollapsed,
        source: range.source,
      );
    }
    return result.finish();
  }

  /// For each region its [FoldSource.index], and [_collapsed] if it is folded.
  late final Uint8List _states = Uint8List(length);

  static const _collapsed = 4;

  /// The index of the region around each one, or -1.
  late final Int32List _parents = _findParents();

  Int32List _findParents() {
    final parents = Int32List(length);
    var parent = -1;
    for (var i = 0; i < length; i++) {
      while (parent != -1 &&
          !(_startLines[parent] <= _startLines[i] &&
              _endLines[parent] >= _endLines[i])) {
        parent = parents[parent];
      }
      parents[i] = parent;
      parent = i;
    }
    return parents;
  }

  int get length => _startLines.length;

  int getStartLineNumber(int index) => _startLines[index];
  int getEndLineNumber(int index) => _endLines[index];
  FoldingRangeKind? getKind(int index) => _kinds?[index];

  /// Whether who found the regions knows kinds.
  bool get hasKinds => _kinds != null;

  bool isCollapsed(int index) => _states[index] & _collapsed != 0;

  void setCollapsed(int index, {required bool isCollapsed}) => _states[index] =
      isCollapsed ? _states[index] | _collapsed : _states[index] & ~_collapsed;

  FoldSource getSource(int index) =>
      FoldSource.values[_states[index] & ~_collapsed];

  /// Folds or unfolds all regions of a [kind], and returns whether there are any.
  bool setCollapsedAllOfKind(
    FoldingRangeKind kind, {
    required bool isCollapsed,
  }) {
    var hasAny = false;
    for (final (i, other) in (_kinds ?? const []).indexed) {
      if (other == kind) {
        setCollapsed(i, isCollapsed: isCollapsed);
        hasAny = true;
      }
    }
    return hasAny;
  }

  FoldingRegion toRegion(int index) => FoldingRegion(this, index);

  FoldRange toFoldRange(int index) => FoldRange(
    _startLines[index],
    _endLines[index],
    kind: getKind(index),
    isCollapsed: isCollapsed(index),
    source: getSource(index),
  );

  /// The index of the smallest region around the region [index], or -1.
  int getParentIndex(int index) => _parents[index];

  /// The index of the last region that starts at [line] or above it, or -1.
  int findLastStart(int line) {
    var low = 0;
    var high = length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (line < _startLines[middle]) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low - 1;
  }

  /// The index of the smallest region with [line], or -1.
  int findRange(int line) {
    var index = findLastStart(line);
    while (index != -1 && _endLines[index] < line) {
      index = _parents[index];
    }
    return index;
  }

  @override
  String toString() =>
      [for (var i = 0; i < length; i++) toFoldRange(i)].join(', ');

  /// What is to be shown when these regions were found in a text of [lineCount] lines, and
  /// [kept] has those that were folded until now or that the user has made.
  ///
  /// A region of [kept] with the same first line as one here leaves only its state, if the
  /// user has not made it. It is unfolded if its end has moved and [hasCursor] says that
  /// there is a cursor within the lines that it would hide. Where two regions overlap,
  /// that of the user stays, or else the first one.
  FoldingRegions mergeWith(
    FoldingRegions kept, {
    required int lineCount,
    bool Function(int startLine, int endLine)? hasCursor,
  }) {
    final result = _RegionsBuilder(length + kept.length);
    final hasUserDefined = [
      for (var i = 0; i < kept.length; i++) kept.getSource(i),
    ].contains(FoldSource.userDefined);

    // The last lines of the regions around the next one.
    final around = <int>[];
    var lastStart = 0;
    void add(
      FoldingRegions from,
      int index,
      bool isCollapsed,
      FoldSource source,
    ) {
      final start = from._startLines[index];
      final end = from._endLines[index];
      while (around.isNotEmpty && around.last < start) {
        around.removeLast();
      }
      if (start > lastStart &&
          start < end &&
          end <= lineCount &&
          (around.isEmpty || around.last >= end)) {
        result.add(
          start,
          end,
          kind: from.getKind(index),
          isCollapsed: isCollapsed,
          source: source,
        );
        lastStart = start;
        around.add(end);
      }
    }

    bool isOverlapped(int index, int nextKept) {
      final end = _endLines[index];
      for (
        var i = nextKept;
        i < kept.length && kept._startLines[i] <= end;
        i++
      ) {
        if (kept.getSource(i) == .userDefined && kept._endLines[i] > end) {
          return true;
        }
      }
      return false;
    }

    var i = 0;
    var k = 0;
    while (i < length || k < kept.length) {
      if (k == kept.length ||
          i < length && _startLines[i] < kept._startLines[k]) {
        if (!hasUserDefined || !isOverlapped(i, k)) {
          add(this, i, isCollapsed(i), getSource(i));
        }
        i++;
        continue;
      }
      final wasCollapsed = kept.isCollapsed(k);
      final source = kept.getSource(k);
      if (i == length || _startLines[i] > kept._startLines[k]) {
        final isLost = wasCollapsed && source == .provider;
        add(kept, k, wasCollapsed, isLost ? .recovered : source);
      } else {
        if (source == .userDefined) {
          add(kept, k, wasCollapsed, source);
        } else {
          final start = _startLines[i];
          final end = _endLines[i];
          final staysCollapsed =
              wasCollapsed &&
              (end == kept._endLines[k] ||
                  !(hasCursor?.call(start + 1, end + 1) ?? false));
          add(this, i, staysCollapsed, .provider);
        }
        i++;
      }
      k++;
    }
    return result.finish();
  }
}

/// Collects up to [maxLength] regions.
class _RegionsBuilder(int maxLength) {
  final Uint32List _startLines = Uint32List(maxLength);
  final Uint32List _endLines = Uint32List(maxLength);
  final Uint8List _states = Uint8List(maxLength);
  final List<FoldingRangeKind?> _kinds = [];
  bool _hasKinds = false;

  void add(
    int startLine,
    int endLine, {
    required FoldingRangeKind? kind,
    required bool isCollapsed,
    required FoldSource source,
  }) {
    final index = _kinds.length;
    _startLines[index] = startLine;
    _endLines[index] = endLine;
    _states[index] =
        source.index | (isCollapsed ? FoldingRegions._collapsed : 0);
    _kinds.add(kind);
    _hasKinds = _hasKinds || kind != null;
  }

  FoldingRegions finish() {
    final length = _kinds.length;
    return FoldingRegions(
      _startLines.sublist(0, length),
      _endLines.sublist(0, length),
      kinds: _hasKinds ? _kinds : null,
    ).._states.setRange(0, length, _states);
  }
}

/// One of [FoldingRegions], with its present state.
class const FoldingRegion(
  final FoldingRegions _regions,

  /// Its place among them.
  final int index,
) {
  int get startLineNumber => _regions.getStartLineNumber(index);
  int get endLineNumber => _regions.getEndLineNumber(index);
  int get parentIndex => _regions.getParentIndex(index);
  bool get isCollapsed => _regions.isCollapsed(index);

  /// Whether all of its lines are lines of [other].
  bool isInside(FoldingRegion other) =>
      other.startLineNumber <= startLineNumber &&
      endLineNumber <= other.endLineNumber;

  /// Whether it hides [lineNumber] when it is folded.
  bool hidesLine(int lineNumber) =>
      startLineNumber < lineNumber && lineNumber <= endLineNumber;

  @override
  String toString() => '${_regions.toFoldRange(index)}';
}
