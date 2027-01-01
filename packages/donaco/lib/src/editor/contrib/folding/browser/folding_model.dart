import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../../base/common/arrays_find.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/core/misc/eol_counter.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';
import '../../../common/text_model_events.dart';
import 'folding_ranges.dart';

/// Gives the regions of a [FoldingModel] their look.
abstract interface class IDecorationProvider {
  /// [isHidden] says that a folded region is around it. [isManual] says that the region is
  /// not one that the text has by itself.
  ModelDecorationOptions getDecorationOptions({
    required bool isCollapsed,
    required bool isHidden,
    required bool isManual,
  });

  /// Returns null and changes nothing if the decorations can be seen no longer.
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  );
}

/// The first lines of some selections.
class SelectedLines(Iterable<Selection> selections) {
  final List<int> _lines = [
    for (final selection in selections) selection.startLineNumber,
  ]..sort();

  /// Whether one of them is from [startLine] to [endLine].
  bool startsInside(int startLine, int endLine) {
    final index = findFirstIdxMonotonousOrArrLen(
      _lines,
      (line) => startLine <= line,
    );
    return index < _lines.length && _lines[index] <= endLine;
  }
}

/// A region to come back to, see [FoldingModel.applyMemento].
@immutable
class const FoldMemento({
  required final int startLineNumber,
  required final int endLineNumber,
  final bool isCollapsed = true,
  final FoldSource source = .provider,

  /// Of the first and the last line that the region hides. The region does not come back if
  /// they are others. Null if that does not matter.
  final int? checksum,
});

/// The regions of a text and which of them are folded.
///
/// Decorations move the regions with the text until somebody has found the new ones, see
/// [update].
class FoldingModel(
  final ITextModel text,
  final IDecorationProvider _decorationProvider,
) extends Disposable {
  this {
    registerDisposable(text.onDidChangeContent.listen(_edits.follow));
  }

  late final _onDidChange = registerDisposable(Emitter<void>());

  /// There are other regions, or some were folded or unfolded.
  Event<void> get onDidChange => _onDidChange.event;

  FoldingRegions get regions => _regions;
  FoldingRegions _regions = .empty();

  /// The decoration of each region, and its look.
  List<String> _ids = const [];
  List<ModelDecorationOptions> _looks = const [];

  /// The edits since [_regions] was set.
  late final _edits = _LineEdits(text);

  @override
  void dispose() {
    final ids = _ids;
    _ids = const [];
    _regions = .empty();
    if (ids.isNotEmpty) {
      _decorationProvider.changeDecorations(
        (accessor) => accessor.deltaDecorations(ids, const []),
      );
    }
    super.dispose();
  }

  // region Other regions

  /// Shows [found], the regions that the text has now.
  ///
  /// Those that are folded and those that the user has made stay, see
  /// [FoldingRegions.mergeWith]. A region is unfolded if one of [cursors] would be hidden.
  void update(FoldingRegions found, [SelectedLines? cursors]) => _show(
    found.mergeWith(
      .fromRanges(_getFoldedOrManual(cursors)),
      lineCount: text.lineCount,
      hasCursor: cursors?.startsInside,
    ),
  );

  /// Makes folded regions of what was selected, in the order of their lines.
  void addManualRanges(List<FoldRange> ranges) =>
      _show(_regions.mergeWith(.fromRanges(ranges), lineCount: text.lineCount));

  /// Takes the regions away that the user has made: the smallest one around each of [ranges]
  /// that is empty, or all if there is none around it, and those that touch the lines of
  /// one that is not.
  void removeManualRanges(List<Range> ranges) {
    bool isManual(int index) => _regions.getSource(index) != .provider;

    final removed = <int>{};
    for (final range in ranges.where((range) => range.isEmpty)) {
      var index = _regions.findRange(range.startLineNumber);
      while (index != -1 && !isManual(index)) {
        index = _regions.getParentIndex(index);
      }
      removed.add(index);
    }
    bool isSelected(FoldRange region) => ranges.any(
      (range) =>
          !range.isEmpty &&
          range.startLineNumber <= region.endLineNumber &&
          region.startLineNumber <= range.endLineNumber,
    );
    _show(
      .fromRanges([
        for (var i = 0; i < _regions.length; i++)
          if (_regions.toFoldRange(i) case final region
              when !isManual(i) ||
                  !removed.contains(-1) &&
                      !removed.contains(i) &&
                      !isSelected(region))
            region,
      ]),
    );
  }

  /// The regions that do not come from the text alone, where they are now.
  List<FoldRange> _getFoldedOrManual([SelectedLines? cursors]) => [
    for (var i = 0; i < _regions.length; i++)
      if (_regions.toFoldRange(i)
          case FoldRange(:final kind, :final isCollapsed, :final source)
          when isCollapsed || source != .provider)
        if (_linesNow(i) case (:final startLineNumber, :final endLineNumber))
          FoldRange(
            startLineNumber,
            endLineNumber,
            kind: kind,
            isCollapsed:
                isCollapsed &&
                !(cursors?.startsInside(startLineNumber + 1, endLineNumber) ??
                    false),
            source: source,
          ),
  ];

  /// Where the region [index] is after the edits since it was found.
  ({int startLineNumber, int endLineNumber})? _linesNow(int index) {
    final start = _edits.followLine(_regions.getStartLineNumber(index));
    final end = _edits.followLine(_regions.getEndLineNumber(index));
    if (start != null && end != null) {
      return (startLineNumber: start, endLineNumber: end);
    }
    return switch (text.getDecorationRange(_ids[index])) {
      Range(:final startLineNumber, :final endLineNumber) => (
        startLineNumber: startLineNumber,
        endLineNumber: endLineNumber,
      ),
      null => null,
    };
  }

  /// Whether the decoration of the region [index] has the range that it would get now.
  bool _isInPlace(int index, int startLine, int endLine) {
    final start = _edits.followLine(_regions.getStartLineNumber(index));
    final end = _edits.followLine(_regions.getEndLineNumber(index));
    return start != null && end != null
        ? start == startLine && end == endLine
        : text.getDecorationRange(_ids[index]) == _rangeOf(startLine, endLine);
  }

  Range _rangeOf(int startLine, int endLine) => Range(
    startLine,
    text.getLineMaxColumn(startLine),
    endLine,
    text.getLineMaxColumn(endLine),
  );

  /// Shows [regions] in place of those that are there. A decoration that is right already
  /// stays, so that nothing has to be painted again after most edits.
  void _show(FoldingRegions regions) {
    final ids = List.filled(regions.length, '');
    final looks = <ModelDecorationOptions>[];
    final removed = <String>[];
    final added = <ModelDeltaDecoration>[];
    final places = <int>[];

    var old = 0;
    int? oldStart;
    void removeOld() {
      removed.add(_ids[old++]);
      oldStart = null;
    }

    var hiddenEnd = -1;
    for (var i = 0; i < regions.length; i++) {
      final start = regions.getStartLineNumber(i);
      final end = regions.getEndLineNumber(i);
      final isCollapsed = regions.isCollapsed(i);
      final look = _decorationProvider.getDecorationOptions(
        isCollapsed: isCollapsed,
        isHidden: end <= hiddenEnd,
        isManual: regions.getSource(i) != .provider,
      );
      looks.add(look);
      if (isCollapsed) hiddenEnd = max(hiddenEnd, end);

      while (old < _ids.length &&
          (oldStart ??= _linesNow(old)?.startLineNumber ?? 0) < start) {
        removeOld();
      }
      if (old < _ids.length &&
          oldStart == start &&
          identical(_looks[old], look) &&
          _isInPlace(old, start, end)) {
        ids[i] = _ids[old++];
        oldStart = null;
      } else {
        added.add(
          ModelDeltaDecoration(range: _rangeOf(start, end), options: look),
        );
        places.add(i);
      }
    }
    while (old < _ids.length) {
      removeOld();
    }

    void set() {
      _ids = ids;
      _looks = looks;
      _regions = regions;
      _edits.forget();
    }

    if (removed.isEmpty && added.isEmpty) {
      set();
    } else {
      // Who hears of the decorations can ask for the regions.
      _decorationProvider.changeDecorations((accessor) {
        final made = accessor.deltaDecorations(removed, added);
        for (final (n, i) in places.indexed) {
          ids[i] = made[n];
        }
        set();
      });
      // Another text is shown.
      if (!identical(_regions, regions)) return;
    }
    _onDidChange.fire(null);
  }

  // endregion

  // region A state to come back to

  /// The regions that are folded or that the user has made.
  List<FoldMemento> getMemento() => [
    for (final FoldRange(
          :startLineNumber,
          :endLineNumber,
          :isCollapsed,
          :source,
        )
        in _getFoldedOrManual())
      if (_isInText(startLineNumber, endLineNumber))
        FoldMemento(
          startLineNumber: startLineNumber,
          endLineNumber: endLineNumber,
          isCollapsed: isCollapsed,
          source: source,
          checksum: _getChecksum(startLineNumber + 1, endLineNumber),
        ),
  ];

  /// Folds the regions of [state] whose lines have not changed since.
  void applyMemento(List<FoldMemento> state) => _show(
    _regions.mergeWith(
      .fromRanges([
        for (final FoldMemento(
              startLineNumber: start,
              endLineNumber: end,
              :isCollapsed,
              :source,
              :checksum,
            )
            in state)
          if (_isInText(start, end) &&
              (checksum == null || checksum == _getChecksum(start + 1, end)))
            FoldRange(start, end, isCollapsed: isCollapsed, source: source),
      ]),
      lineCount: text.lineCount,
    ),
  );

  bool _isInText(int start, int end) =>
      1 <= start && start < end && end <= text.lineCount;

  /// The same in each run and on each platform, as a state can be stored.
  int _getChecksum(int line, int otherLine) {
    var hash = 149417;
    for (final content in [
      text.getLineContent(line),
      text.getLineContent(otherLine),
    ]) {
      for (var i = 0; i < content.length; i++) {
        hash = (hash * 31 + content.codeUnitAt(i)).toSigned(32);
      }
    }
    return hash.remainder(1000000);
  }

  // endregion

  // region Questions

  /// The smallest region with [lineNumber].
  FoldingRegion? getRegionAtLine(int lineNumber) =>
      switch (_regions.findRange(lineNumber)) {
        -1 => null,
        final index => _regions.toRegion(index),
      };

  /// All regions with [lineNumber], the smallest first. The level of that one is 1.
  List<FoldingRegion> getAllRegionsAtLine(
    int lineNumber, [
    bool Function(FoldingRegion region, int level)? filter,
  ]) {
    final result = <FoldingRegion>[];
    var level = 1;
    for (
      var index = _regions.findRange(lineNumber);
      index != -1;
      index = _regions.getParentIndex(index)
    ) {
      final region = _regions.toRegion(index);
      if (filter == null || filter(region, level++)) result.add(region);
    }
    return result;
  }

  /// The regions inside of [region], or all. The largest have the level 1.
  List<FoldingRegion> getRegionsInside(
    FoldingRegion? region, [
    bool Function(FoldingRegion region, int level)? filter,
  ]) {
    final result = <FoldingRegion>[];
    final end = region?.endLineNumber;
    final around = <int>[];
    for (
      var i = region == null ? 0 : region.index + 1;
      i < _regions.length;
      i++
    ) {
      final start = _regions.getStartLineNumber(i);
      if (end != null && start >= end) break;
      while (around.isNotEmpty && around.last < start) {
        around.removeLast();
      }
      around.add(_regions.getEndLineNumber(i));
      final inside = _regions.toRegion(i);
      if (filter == null || filter(inside, around.length)) result.add(inside);
    }
    return result;
  }

  /// Where a user gets to who leaves the region at [lineNumber]: its first line, or from
  /// there that of the region around it.
  int? getParentFoldLine(int lineNumber) =>
      switch (_regions.findRange(lineNumber)) {
        -1 => null,
        final index when _regions.getStartLineNumber(index) != lineNumber =>
          _regions.getStartLineNumber(index),
        final index => _startOf(_regions.getParentIndex(index)),
      };

  /// The first line of the region before the one that starts at [lineNumber], if both are in
  /// the same one. If none starts there it is that of the last region above.
  int? getPreviousFoldLine(int lineNumber) {
    final index = _regions.findLastStart(lineNumber);
    if (_startOf(index) != lineNumber) return _startOf(index);
    final parent = _regions.getParentIndex(index);
    var previous = index - 1;
    if (previous == parent) return null;
    while (_regions.getParentIndex(previous) != parent) {
      previous = _regions.getParentIndex(previous);
    }
    return _startOf(previous);
  }

  /// The first line of the region after the one that starts at [lineNumber], if both are in
  /// the same one. If none starts there it is that of the next region below.
  int? getNextFoldLine(int lineNumber) {
    final index = _regions.findLastStart(lineNumber);
    if (_startOf(index) != lineNumber) return _startOf(index + 1);
    final next = _regions.findLastStart(_regions.getEndLineNumber(index)) + 1;
    return next < _regions.length &&
            _regions.getParentIndex(next) == _regions.getParentIndex(index)
        ? _startOf(next)
        : null;
  }

  int? _startOf(int index) => 0 <= index && index < _regions.length
      ? _regions.getStartLineNumber(index)
      : null;

  // endregion

  // region Folding

  /// Folds those of [toggled] that are not folded, and unfolds the others. One that is there
  /// more than once counts once.
  void toggleCollapseState(Iterable<FoldingRegion> toggled) {
    final isToggled = Uint8List(_regions.length);
    var left = 0;
    for (final FoldingRegion(:index) in toggled) {
      // One that somebody has kept can be gone.
      if (index >= _regions.length) continue;
      left += 1 - isToggled[index];
      isToggled[index] = 1;
    }
    if (left == 0) return;
    _decorationProvider.changeDecorations((accessor) {
      // Up to this line regions can have another look.
      var changedEnd = -1;
      var hiddenEnd = -1;
      for (var i = 0; i < _regions.length; i++) {
        final end = _regions.getEndLineNumber(i);
        if (isToggled[i] == 1) {
          left--;
          _regions.setCollapsed(i, isCollapsed: !_regions.isCollapsed(i));
          changedEnd = max(changedEnd, end);
        }
        final isCollapsed = _regions.isCollapsed(i);
        if (end <= changedEnd) {
          final look = _decorationProvider.getDecorationOptions(
            isCollapsed: isCollapsed,
            isHidden: end <= hiddenEnd,
            isManual: _regions.getSource(i) != .provider,
          );
          if (!identical(look, _looks[i])) {
            accessor.changeDecorationOptions(_ids[i], look);
            _looks[i] = look;
          }
        } else if (left == 0) {
          break;
        }
        if (isCollapsed) hiddenEnd = max(hiddenEnd, end);
      }
    });
    // Another text is shown.
    if (left > 0) return;
    _onDidChange.fire(null);
  }

  /// Folds or unfolds the smallest region at each of [lineNumbers], and what is inside of it
  /// down to the same state, up to as many [levels]. Null stands for all levels.
  void toggleAtLines(List<int> lineNumbers, {int? levels = 1}) =>
      toggleCollapseState([
        for (final region in _regionsAtLines(lineNumbers)) ...[
          region,
          ..._insideToSet(region, !region.isCollapsed, levels),
        ],
      ]);

  /// Folds or unfolds the smallest region at each of [lineNumbers] and what is inside of it,
  /// up to as many [levels]. Null stands for all levels, and for all lines.
  void setCollapsedDown({
    required bool isCollapsed,
    int? levels,
    List<int>? lineNumbers,
  }) => toggleCollapseState(
    lineNumbers == null || lineNumbers.isEmpty
        ? _insideToSet(null, isCollapsed, levels)
        : [
            for (final region in _regionsAtLines(lineNumbers)) ...[
              if (region.isCollapsed != isCollapsed) region,
              ..._insideToSet(region, isCollapsed, levels),
            ],
          ],
  );

  /// Folds or unfolds as many [levels] of regions around each of [lineNumbers].
  void setCollapsedUp(
    List<int> lineNumbers, {
    required bool isCollapsed,
    required int levels,
  }) => toggleCollapseState([
    for (final lineNumber in lineNumbers)
      ...getAllRegionsAtLine(
        lineNumber,
        (region, level) => region.isCollapsed != isCollapsed && level <= levels,
      ),
  ]);

  /// Folds or unfolds one region around each of [lineNumbers], the smallest that is not yet.
  void setNextCollapsed(List<int> lineNumbers, {required bool isCollapsed}) =>
      toggleCollapseState([
        for (final lineNumber in lineNumbers)
          ?getAllRegionsAtLine(
            lineNumber,
            (region, _) => region.isCollapsed != isCollapsed,
          ).firstOrNull,
      ]);

  /// Folds or unfolds all regions of a [level] but those with one of the lines [except].
  void setCollapsedAtLevel(
    int level, {
    required bool isCollapsed,
    required SelectedLines except,
  }) => toggleCollapseState(
    getRegionsInside(
      null,
      (region, regionLevel) =>
          regionLevel == level &&
          region.isCollapsed != isCollapsed &&
          !except.startsInside(region.startLineNumber, region.endLineNumber),
    ),
  );

  /// Folds or unfolds all regions but the smallest one at each of [lineNumbers], what is
  /// around it and what is inside of it.
  void setCollapsedForRest(List<int> lineNumbers, {required bool isCollapsed}) {
    final kept = _regionsAtLines(lineNumbers).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    var next = 0;
    var keptEnd = 0;
    toggleCollapseState(
      getRegionsInside(null, (region, _) {
        if (next < kept.length && kept[next].index == region.index) {
          keptEnd = max(keptEnd, region.endLineNumber);
          next++;
        }
        return region.isCollapsed != isCollapsed &&
            region.endLineNumber > keptEnd &&
            (next == kept.length ||
                kept[next].startLineNumber > region.endLineNumber);
      }),
    );
  }

  /// Folds or unfolds all regions with a first line that matches [pattern].
  void setCollapsedForMatchingLines(
    RegExp pattern, {
    required bool isCollapsed,
  }) => toggleCollapseState(
    getRegionsInside(
      null,
      (region, _) =>
          region.isCollapsed != isCollapsed &&
          pattern.hasMatch(text.getLineContent(region.startLineNumber)),
    ),
  );

  /// Folds or unfolds all regions of a [kind].
  void setCollapsedForKind(
    FoldingRangeKind kind, {
    required bool isCollapsed,
  }) => toggleCollapseState(
    getRegionsInside(
      null,
      (region, _) =>
          region.isCollapsed != isCollapsed &&
          _regions.getKind(region.index) == kind,
    ),
  );

  Iterable<FoldingRegion> _regionsAtLines(List<int> lineNumbers) => ({
    for (final lineNumber in lineNumbers) _regions.findRange(lineNumber),
  }..remove(-1)).map(_regions.toRegion);

  List<FoldingRegion> _insideToSet(
    FoldingRegion? region,
    bool isCollapsed,
    int? levels,
  ) => levels == 1
      ? const []
      : getRegionsInside(
          region,
          (inside, level) =>
              inside.isCollapsed != isCollapsed &&
              (levels == null || level < levels),
        );

  // endregion
}

/// Edits of a text, by lines. It tells where a line is now, without asking a decoration.
class _LineEdits(final ITextModel _text) {
  /// More take too long to go through.
  static const _max = 16;

  /// In the place of the lines from `first` to `last` there are `delta` more. Null if it is
  /// not known what has changed.
  List<({int first, int last, int delta})>? _edits = [];
  late int _versionId = _text.versionId;

  void forget() {
    _edits = [];
    _versionId = _text.versionId;
  }

  void follow(ModelContentChangedEvent event) {
    final before = event.versionId - event.detailedReasons.length;
    // Who was asked before this event knew the edit already.
    if (event.versionId <= _versionId) return;
    final edits = before == _versionId && !event.isFlush ? _edits : null;
    _versionId = event.versionId;
    if (edits == null ||
        edits.length + (event.isEolChange ? 0 : event.changes.length) > _max) {
      _edits = null;
      return;
    }
    if (event.isEolChange) return;
    for (final change in event.changes) {
      final Range(startLineNumber: first, endLineNumber: last) = change.range;
      final edit = (
        first: first,
        last: last,
        delta: countEol(change.text).eolCount - (last - first),
      );
      // Letter after letter in one line.
      if (edit.delta != 0 || edits.lastOrNull != edit) edits.add(edit);
    }
  }

  /// Where [line] is now, or null if it was changed itself or nobody knows.
  int? followLine(int line) {
    final edits = _edits;
    if (edits == null || _versionId != _text.versionId) return null;
    for (final (:first, :last, :delta) in edits) {
      if (line > last) {
        line += delta;
      } else if (line >= first) {
        return null;
      }
    }
    return line;
  }
}
