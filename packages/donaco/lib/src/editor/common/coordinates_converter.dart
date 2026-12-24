import 'core/position.dart';
import 'core/range.dart';
import 'model.dart';

/// Translates between the positions of the text and those of the view, where
/// lines can be wrapped or hidden.
abstract interface class ICoordinatesConverter {
  // View -> Model conversion and related methods

  Position convertViewPositionToModelPosition(Position viewPosition);
  Range convertViewRangeToModelRange(Range viewRange);
  Position validateViewPosition(
    Position viewPosition,
    Position expectedModelPosition,
  );
  Range validateViewRange(Range viewRange, Range expectedModelRange);

  // Model -> View conversion and related methods

  /// With [allowZeroLineNumber] it returns 0 when there are hidden lines at the
  /// top and the position is in the hidden area. When the model position is in
  /// a hidden area, [belowHiddenRanges] says whether to return the first view
  /// position after or before.
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber,
    bool belowHiddenRanges,
  });

  /// [affinity] only has an effect if the range is empty.
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  });
  bool modelPositionIsVisible(Position modelPosition);
  int getModelLineViewLineCount(int modelLineNumber);
  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn);
}

/// For a view that shows each line of the text as it is.
class IdentityCoordinatesConverter(final ITextModel _model)
    implements ICoordinatesConverter {
  // View -> Model conversion and related methods

  @override
  Position convertViewPositionToModelPosition(Position viewPosition) =>
      _model.validatePosition(viewPosition);

  @override
  Range convertViewRangeToModelRange(Range viewRange) =>
      _model.validateRange(viewRange);

  @override
  Position validateViewPosition(
    Position viewPosition,
    Position expectedModelPosition,
  ) => _model.validatePosition(expectedModelPosition);

  @override
  Range validateViewRange(Range viewRange, Range expectedModelRange) =>
      _model.validateRange(expectedModelRange);

  // Model -> View conversion and related methods

  @override
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber = false,
    bool belowHiddenRanges = false,
  }) => _model.validatePosition(modelPosition);

  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) => _model.validateRange(modelRange);

  bool _hasLine(int lineNumber) =>
      lineNumber >= 1 && lineNumber <= _model.lineCount;

  @override
  bool modelPositionIsVisible(Position modelPosition) =>
      _hasLine(modelPosition.lineNumber);

  bool modelRangeIsVisible(Range modelRange) =>
      _hasLine(modelRange.startLineNumber) &&
      _hasLine(modelRange.endLineNumber);

  @override
  int getModelLineViewLineCount(int modelLineNumber) => 1;

  @override
  int getViewLineNumberOfModelPosition(int modelLineNumber, int modelColumn) =>
      modelLineNumber;
}
