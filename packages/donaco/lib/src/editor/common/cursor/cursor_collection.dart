import 'package:collection/collection.dart';

import '../../../base/common/arrays_find.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import 'cursor_context.dart';
import 'one_cursor.dart';

/// All cursors of an editor.
class CursorCollection(var CursorContext _context) {
  /// The first is the primary cursor, which is always there. The others are the
  /// secondary cursors.
  List<Cursor> _cursors = [Cursor(_context)];

  /// The cursor that was added / moved last (think Ctrl+drag), as its index in
  /// [_cursors]. 0 if there is none.
  int _lastAddedCursorIndex = 0;

  void dispose() {
    for (final cursor in _cursors) {
      cursor.dispose(_context);
    }
  }

  void startTrackingSelections() {
    for (final cursor in _cursors) {
      cursor.startTrackingSelection(_context);
    }
  }

  void stopTrackingSelections() {
    for (final cursor in _cursors) {
      cursor.stopTrackingSelection(_context);
    }
  }

  void updateContext(CursorContext context) => _context = context;

  void ensureValidState() {
    for (final cursor in _cursors) {
      cursor.ensureValidState(_context);
    }
  }

  /// The selections where the edits of the text moved them, without those whose
  /// ranges were taken out of the text.
  List<Selection> readSelectionFromMarkers() => [
    for (final cursor in _cursors) ?cursor.readSelectionFromMarkers(_context),
  ];

  List<CursorState> getAll() => [
    for (final cursor in _cursors) cursor.asCursorState(),
  ];

  bool get hasOne => _cursors.length == 1;

  List<Position> getViewPositions() => [
    for (final cursor in _cursors) cursor.viewState.position,
  ];

  static int _compareViewPositions(Cursor a, Cursor b) =>
      a.viewState.position.compareTo(b.viewState.position);

  Position get topMostViewPosition =>
      findFirstMin(_cursors, _compareViewPositions)!.viewState.position;

  Position get bottomMostViewPosition =>
      findLastMax(_cursors, _compareViewPositions)!.viewState.position;

  List<Selection> getSelections() => [
    for (final cursor in _cursors) cursor.modelState.selection,
  ];

  List<Selection> getViewSelections() => [
    for (final cursor in _cursors) cursor.viewState.selection,
  ];

  void setSelections(List<Selection> selections) =>
      setStates(PartialModelCursorState.fromSelections(selections));

  CursorState get primaryCursor => _cursors.first.asCursorState();

  /// Gives each cursor its state, and creates or disposes of secondary cursors
  /// as necessary to match the number of [states]. There has to be at least
  /// one.
  void setStates(List<PartialCursorState> states) {
    _setState(_cursors.first, states.first);

    while (_cursors.length < states.length) {
      _cursors.add(Cursor(_context));
      _lastAddedCursorIndex = _cursors.length - 1;
    }
    while (_cursors.length > states.length) {
      _removeLastCursor();
    }

    for (var i = 1; i < states.length; i++) {
      _setState(_cursors[i], states[i]);
    }
  }

  void _setState(Cursor cursor, PartialCursorState state) => cursor.setState(
    _context,
    modelState: state.modelState,
    viewState: state.viewState,
  );

  void killSecondaryCursors() {
    while (_cursors.length > 1) {
      _removeLastCursor();
    }
  }

  void _removeLastCursor() {
    _cursors.removeLast().dispose(_context);
    if (_lastAddedCursorIndex >= _cursors.length) {
      _lastAddedCursorIndex--;
    }
  }

  int get lastAddedCursorIndex => _lastAddedCursorIndex;

  /// Whether each cursor is behind the one before it in the list and does not
  /// touch it. That is so after most keys, and then there is nothing to merge.
  bool get _areInOrderAndApart {
    for (var i = 1; i < _cursors.length; i++) {
      if (!_cursors[i - 1].modelState.selection.endPosition.isBefore(
        _cursors[i].modelState.selection.startPosition,
      )) {
        return false;
      }
    }
    return true;
  }

  /// Merges the cursors that overlap, or that touch when one of them selects
  /// nothing. Of two the one that is first in the list stays.
  ///
  /// Upstream takes each merged cursor out of its lists at once. Here all are
  /// taken out together at the end, so that the time does not grow with the
  /// square of their number.
  void normalize() {
    if (_cursors.length == 1 ||
        !_context.cursorConfig.multiCursorMergeOverlapping ||
        _areInOrderAndApart) {
      return;
    }

    final selections = getSelections();
    final sorted = List.generate(selections.length, (i) => i);
    mergeSort(
      sorted,
      compare: (a, b) =>
          Range.compareRangesUsingStarts(selections[a], selections[b]),
    );

    /// The cursors that are gone, by index.
    final removed = List.filled(selections.length, false);

    /// The cursors whose selection has grown.
    final grown = <int>{};
    var lastAdded = _lastAddedCursorIndex;

    var current = sorted.first;
    for (final next in sorted.skip(1)) {
      final currentSelection = selections[current];
      final nextSelection = selections[next];

      final bool shouldMerge;
      if (nextSelection.isEmpty || currentSelection.isEmpty) {
        // Merge touching cursors if one of them is collapsed
        shouldMerge = nextSelection.startPosition.isBeforeOrEqual(
          currentSelection.endPosition,
        );
      } else {
        // Merge only overlapping cursors (i.e. allow touching ranges)
        shouldMerge = nextSelection.startPosition.isBefore(
          currentSelection.endPosition,
        );
      }

      if (!shouldMerge) {
        current = next;
        continue;
      }

      final (winner, loser) = current < next
          ? (current, next)
          : (next, current);
      final winnerSelection = selections[winner];
      final loserSelection = selections[loser];

      if (loserSelection != winnerSelection) {
        // Give more importance to the last added cursor (think Ctrl-dragging +
        // hitting another cursor)
        final Selection leading;
        if (loser == lastAdded) {
          leading = loserSelection;
          lastAdded = winner;
        } else {
          // Winner takes it all
          leading = winnerSelection;
        }
        selections[winner] = Selection.fromRange(
          loserSelection.plusRange(winnerSelection),
          leading.direction,
        );
        grown.add(winner);
      }

      removed[loser] = true;
      if (loser == lastAdded) {
        // As upstream has it, the cursor before it counts as the last one.
        do {
          lastAdded--;
        } while (removed[lastAdded]);
      }
      current = winner;
    }

    final remaining = <Cursor>[];
    for (final (i, cursor) in _cursors.indexed) {
      if (i == lastAdded) {
        _lastAddedCursorIndex = remaining.length;
      }
      if (removed[i]) {
        cursor.dispose(_context);
        continue;
      }
      if (grown.contains(i)) {
        _setState(cursor, PartialModelCursorState.fromSelection(selections[i]));
      }
      remaining.add(cursor);
    }
    _cursors = remaining;
  }
}
