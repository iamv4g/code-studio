import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../model.dart';

/// Puts a text before and one behind [_range], which stays selected.
class const SurroundSelectionCommand(
  final Selection _range,
  final String _textBefore,
  final String _textAfter,
) implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    for (final (position, text) in [
      (_range.startPosition, _textBefore),
      (_range.endPosition, _textAfter),
    ]) {
      builder.addTrackedEditOperation(
        Range.fromPositions(position),
        // The builder ignores an edit that inserts an empty text, and then
        // there are not two inverse edits.
        text.isEmpty ? null : text,
      );
    }
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final [before, after, ...] = helper.inverseEditOperations;
    return .fromPositions(
      before.range.endPosition,
      after.range.endPosition.delta(0, -_textAfter.length),
    );
  }
}

/// A surround selection command that runs after composition finished.
class const CompositionSurroundSelectionCommand(
  final Position _position,
  final String _text,
  final String _textAfter,
) implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) =>
      builder.addTrackedEditOperation(
        Range.fromPositions(_position),
        '$_text$_textAfter',
      );

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final range = helper.inverseEditOperations.first.range;
    return Selection(
      range.endLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn - _textAfter.length,
    );
  }
}
