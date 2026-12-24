import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../model.dart';

/// Replaces [range] with [text] and puts the cursor behind it.
class const ReplaceCommand(
  final Range range,
  final String text, {
  @override final bool insertsAutoWhitespace = false,
}) implements ICommand {
  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) =>
      builder.addTrackedEditOperation(range, text);

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => _cursorState(helper.inverseEditOperations.first.range);

  /// The cursor after the edit, which is now at [range].
  Selection _cursorState(Range range) =>
      Selection.fromPositions(range.endPosition);
}

/// Replaces also as many characters behind [range] as [text] has, but nothing
/// of the next line.
class const ReplaceOvertypeCommand(
  super.range,
  super.text, {
  super.insertsAutoWhitespace,
}) extends ReplaceCommand {
  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) =>
      builder.addTrackedEditOperation(
        Range.fromPositions(
          range.startPosition,
          _positionOnLineAfter(
            model,
            range.endPosition,
            text.length - (range.isEmpty ? 0 : 1),
          ),
        ),
        text,
      );
}

/// Selects the new text.
class const ReplaceCommandThatSelectsText(super.range, super.text)
    extends ReplaceCommand {
  @override
  Selection _cursorState(Range range) => Selection.fromRange(range, .ltr);
}

/// Puts the cursor before the new text.
class const ReplaceCommandWithoutChangingPosition(
  super.range,
  super.text, {
  super.insertsAutoWhitespace,
}) extends ReplaceCommand {
  @override
  Selection _cursorState(Range range) =>
      Selection.fromPositions(range.startPosition);
}

/// Puts the cursor at a distance from the end of the new text.
class const ReplaceCommandWithOffsetCursorState(
  super.range,
  super.text, {
  required final int lineNumberDeltaOffset,
  required final int columnDeltaOffset,
  super.insertsAutoWhitespace,
}) extends ReplaceCommand {
  @override
  Selection _cursorState(Range range) => Selection.fromPositions(
    range.endPosition.delta(lineNumberDeltaOffset, columnDeltaOffset),
  );
}

/// Deletes behind [range], which an input method has filled, as many characters
/// as it has.
class const ReplaceOvertypeCommandOnCompositionEnd(Range range)
    extends ReplaceCommand {
  this : super(range, '');

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final end = range.endPosition;
    builder.addTrackedEditOperation(
      Range.fromPositions(
        end,
        _positionOnLineAfter(model, end, model.getValueInRange(range).length),
      ),
      text,
    );
  }
}

/// Leaves the selection where it was.
class ReplaceCommandThatPreservesSelection(
  final Range _range,
  final String _text,
  final Selection _initialSelection, {
  final bool _forceMoveMarkers = false,
}) implements ICommand {
  String? _selectionId;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    builder.addTrackedEditOperation(
      _range,
      _text,
      forceMoveMarkers: _forceMoveMarkers,
    );
    _selectionId = builder.trackSelection(_initialSelection);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId!);
}

/// The position [offset] characters after [position], or the end of its line if
/// that is before it.
///
/// Upstream counts on through the next lines and then goes back to this one.
Position _positionOnLineAfter(ITextModel model, Position position, int offset) {
  if (offset < 0) {
    throw ArgumentError('Unexpected negative delta');
  }
  final column = position.column + offset;
  final maxColumn = model.getLineMaxColumn(position.lineNumber);
  return Position(position.lineNumber, column < maxColumn ? column : maxColumn);
}
