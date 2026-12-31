import 'package:collection/collection.dart';

import '../../../base/common/errors.dart';
import '../core/edit_operation.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../model.dart';
import '../text_model_edit_source.dart';

/// Leaves the text at a cursor as it is. Unlike without a command, the cursor stays
/// in its place when others change what is in front of it.
class SkipCommand(final Selection _selection) implements ICommand {
  late final String _id;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) =>
      _id = builder.trackSelection(_selection);

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_id);

  @override
  bool get insertsAutoWhitespace => false;
}

/// Runs [commands] on [model] as one edit. Each belongs to the selection at the
/// same place of [selectionsBefore]; null is a cursor that does nothing, and so is one
/// behind the last command.
///
/// Of two commands whose edits overlap only the one that comes first is run,
/// and the selection of the other goes away. Returns the selections after the
/// edit, or null if there was nothing to do.
List<Selection>? executeCommands(
  ITextModel model,
  List<Selection> selectionsBefore,
  List<ICommand?> commands, {
  TextModelEditSource? reason,
}) {
  final tracked = _TrackedSelections(model);
  try {
    return _execute(model, selectionsBefore, commands, tracked, reason);
  } finally {
    tracked.dispose();
  }
}

List<Selection>? _execute(
  ITextModel model,
  List<Selection> selectionsBefore,
  List<ICommand?> commands,
  _TrackedSelections tracked,
  TextModelEditSource? reason,
) {
  final operations = <SingleEditOperation>[];
  var isTracked = false;
  for (var i = 0; i < commands.length; i++) {
    final command = commands[i];
    if (command == null) continue;

    final builder = _EditOperationBuilder(i, command, tracked);
    try {
      command.getEditOperations(model, builder);
    } catch (error, stackTrace) {
      // If the command fails, everything it has done is ignored.
      onUnexpectedError(error, stackTrace);
      continue;
    }
    operations.addAll(builder.operations);
    isTracked |= builder.hadTrackedEditOperation;
  }
  if (operations.isEmpty) return null;

  final losers = _findLosers(operations);
  if (losers.contains(0)) {
    // These commands are very messed up
    return null;
  }

  // Remove operations belonging to losing cursors
  final remaining = [
    for (final operation in operations)
      if (!losers.contains(operation.identifier!.major)) operation,
  ];
  if (isTracked && remaining.isNotEmpty) {
    // One is enough to tell the model.
    remaining.first = remaining.first.asTracked();
  }

  // The history gets them without those of the losing cursors too, so that redo
  // does not bring these back.
  return model.pushEditOperations(selectionsBefore, remaining, (inverseEdits) {
        // By the cursor. A list, because this runs with each key.
        final editsOf = List<List<ValidEditOperation>?>.filled(
          commands.length,
          null,
        );
        for (final edit in inverseEdits) {
          // Without an identifier it is perhaps an auto whitespace trim edit.
          if (edit.identifier case final identifier?) {
            (editsOf[identifier.major] ??= []).add(edit);
          }
        }
        return [
          for (var i = 0; i < selectionsBefore.length; i++)
            if (!losers.contains(i))
              switch (editsOf.elementAtOrNull(i)) {
                null => switch (commands.elementAtOrNull(i)) {
                  final SkipCommand command => command.computeCursorState(
                    model,
                    _CursorStateComputerData(const [], tracked),
                  ),
                  _ => selectionsBefore[i],
                },
                final edits => commands[i]!.computeCursorState(
                  model,
                  _CursorStateComputerData(
                    edits..sort(
                      (a, b) => a.identifier!.minor - b.identifier!.minor,
                    ),
                    tracked,
                  ),
                ),
              },
        ];
      }, reason: reason ?? .unknown(name: 'executeCommands')) ??
      [
        for (final (i, selection) in selectionsBefore.indexed)
          if (!losers.contains(i)) selection,
      ];
}

/// Whether each of [operations] starts where the one before it ends, or behind
/// that.
bool _followEachOther(Iterable<SingleEditOperation> operations) {
  Range? previous;
  for (final SingleEditOperation(:range) in operations) {
    if (previous != null && !previous.endsUpTo(range)) {
      return false;
    }
    previous = range;
  }
  return true;
}

extension on Range {
  /// Whether this range ends before [other] starts, or in the same place.
  bool endsUpTo(Range other) => endLineNumber == other.startLineNumber
      ? endColumn <= other.startColumn
      : endLineNumber < other.startLineNumber;
}

/// The cursors whose operations overlap those of a cursor before them.
Set<int> _findLosers(List<SingleEditOperation> operations) {
  if (operations.length == 1) return const {}; // A typed letter with one cursor
  // Nearly all come in the order of the text, or in the opposite one. Then none
  // is lost, also if they touch.
  if (_followEachOther(operations) || _followEachOther(operations.reversed)) {
    return const {};
  }

  // Sort operations with last one first
  final sorted = [...operations];
  mergeSort(
    sorted,
    compare: (a, b) => Range.compareRangesUsingEnds(b.range, a.range),
  );

  final losers = <int>{};

  /// The operations so far that do not overlap. Those of a loser are only taken
  /// out when they are the last. Upstream searches for all of them at once.
  final apart = <SingleEditOperation>[];
  for (final operation in sorted) {
    final major = operation.identifier!.major;
    while (apart.isNotEmpty && !losers.contains(major)) {
      final previous = apart.last;
      final previousMajor = previous.identifier!.major;
      if (!losers.contains(previousMajor)) {
        if (!previous.range.startPosition.isBefore(
          operation.range.endPosition,
        )) {
          break;
        }
        losers.add(previousMajor > major ? previousMajor : major);
        continue;
      }
      apart.removeLast();
    }
    if (!losers.contains(major)) {
      apart.add(operation);
    }
  }
  return losers;
}

/// Selections that move with the edits of the commands.
class _TrackedSelections(final ITextModel model) {
  final List<(String, SelectionDirection)> _ranges = [];

  String add(Selection selection, TrackedRangeStickiness stickiness) {
    final id = model.setTrackedRange(null, selection, stickiness)!;
    _ranges.add((id, selection.direction));
    return '${_ranges.length - 1}';
  }

  Selection operator [](String index) {
    final (id, direction) = _ranges[int.parse(index)];
    return Selection.fromRange(model.getTrackedRange(id)!, direction);
  }

  void dispose() {
    for (final (id, _) in _ranges) {
      model.setTrackedRange(id, null, .alwaysGrowsWhenTypingAtEdges);
    }
  }
}

class _EditOperationBuilder(
  final int _major,
  final ICommand _command,
  final _TrackedSelections _tracked,
) implements IEditOperationBuilder {
  final List<SingleEditOperation> operations = [];
  bool hadTrackedEditOperation = false;

  @override
  void addEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) {
    if (range.isEmpty && text == '') {
      // This command wants to add a no-op => no thank you
      return;
    }
    operations.add(
      SingleEditOperation(
        identifier: .new(_major, operations.length),
        range: range,
        text: text,
        forceMoveMarkers: forceMoveMarkers,
        isAutoWhitespaceEdit: _command.insertsAutoWhitespace,
      ),
    );
  }

  @override
  void addTrackedEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) {
    hadTrackedEditOperation = true;
    addEditOperation(range, text, forceMoveMarkers: forceMoveMarkers);
  }

  @override
  String trackSelection(Selection selection, {bool? trackPreviousOnEmpty}) {
    if (!selection.isEmpty) {
      return _tracked.add(selection, .neverGrowsWhenTypingAtEdges);
    }
    // Try to lock it with surrounding text
    trackPreviousOnEmpty ??=
        selection.startColumn ==
        _tracked.model.getLineMaxColumn(selection.startLineNumber);
    return _tracked.add(
      selection,
      trackPreviousOnEmpty
          ? .growsOnlyWhenTypingBefore
          : .growsOnlyWhenTypingAfter,
    );
  }
}

class const _CursorStateComputerData(
  @override final List<ValidEditOperation> inverseEditOperations,
  final _TrackedSelections _tracked,
) implements ICursorStateComputerData {
  @override
  Selection getTrackedSelection(String id) => _tracked[id];
}
