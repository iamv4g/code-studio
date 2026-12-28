import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import 'cursor_context.dart';

/// Represents a single cursor.
class Cursor(CursorContext context) {
  late SingleCursorState _modelState;
  late SingleCursorState _viewState;

  String? _selTrackedRange;
  bool _trackSelection = true;

  this {
    final start = SingleCursorState(
      const Range(1, 1, 1, 1),
      .simple,
      0,
      const Position(1, 1),
      0,
    );
    setState(context, modelState: start, viewState: start);
  }

  SingleCursorState get modelState => _modelState;
  SingleCursorState get viewState => _viewState;

  void dispose(CursorContext context) => _removeTrackedRange(context);

  void startTrackingSelection(CursorContext context) {
    _trackSelection = true;
    _updateTrackedRange(context);
  }

  void stopTrackingSelection(CursorContext context) {
    _trackSelection = false;
    _removeTrackedRange(context);
  }

  void _updateTrackedRange(CursorContext context) {
    if (!_trackSelection) {
      // don't track the selection
      return;
    }
    _selTrackedRange = context.model.setTrackedRange(
      _selTrackedRange,
      _modelState.selection,
      .alwaysGrowsWhenTypingAtEdges,
    );
  }

  void _removeTrackedRange(CursorContext context) {
    _selTrackedRange = context.model.setTrackedRange(
      _selTrackedRange,
      null,
      .alwaysGrowsWhenTypingAtEdges,
    );
  }

  CursorState asCursorState() => CursorState(_modelState, _viewState);

  /// The selection where the edits of the text moved it. Only while the cursor
  /// tracks it. Null if its range was taken out of the text, as by
  /// [ITextModel.setValue].
  Selection? readSelectionFromMarkers(CursorContext context) {
    final range = context.model.getTrackedRange(_selTrackedRange!);
    if (range == null) {
      return null;
    }
    final selection = _modelState.selection;

    return Selection.fromRange(
      // Avoid selecting text when recovering from markers
      selection.isEmpty && !range.isEmpty ? range.collapseToEnd() : range,
      selection.direction,
    );
  }

  void ensureValidState(CursorContext context) =>
      setState(context, modelState: _modelState, viewState: _viewState);

  static Position _validatePositionWithCache(
    ICursorSimpleModel viewModel,
    Position position,
    Position cacheInput,
    Position cacheOutput,
  ) => position == cacheInput
      ? cacheOutput
      : viewModel.normalizePosition(position, .none);

  static SingleCursorState _validateViewState(
    ICursorSimpleModel viewModel,
    SingleCursorState viewState,
  ) {
    final position = viewState.position;
    final sStartPosition = viewState.selectionStart.startPosition;
    final sEndPosition = viewState.selectionStart.endPosition;

    final validPosition = viewModel.normalizePosition(position, .none);
    final validSStartPosition = _validatePositionWithCache(
      viewModel,
      sStartPosition,
      position,
      validPosition,
    );
    final validSEndPosition = _validatePositionWithCache(
      viewModel,
      sEndPosition,
      sStartPosition,
      validSStartPosition,
    );

    if (position == validPosition &&
        sStartPosition == validSStartPosition &&
        sEndPosition == validSEndPosition) {
      // fast path: the state is valid
      return viewState;
    }

    return SingleCursorState(
      Range.fromPositions(validSStartPosition, validSEndPosition),
      viewState.selectionStartKind,
      viewState.selectionStartLeftoverVisibleColumns +
          sStartPosition.column -
          validSStartPosition.column,
      validPosition,
      viewState.leftoverVisibleColumns + position.column - validPosition.column,
    );
  }

  static bool _isCollapsedAt(Range range, Position position) =>
      range.isEmpty &&
      range.startLineNumber == position.lineNumber &&
      range.startColumn == position.column;

  /// Takes the valid form of a state. Where only one of the two is given, the
  /// other is computed from it. Without both nothing changes.
  void setState(
    CursorContext context, {
    required SingleCursorState? modelState,
    required SingleCursorState? viewState,
  }) {
    final CursorContext(:model, :viewModel, :coordinatesConverter) = context;

    if (viewState != null) {
      viewState = _validateViewState(viewModel, viewState);
    }

    if (modelState != null) {
      // Validate new model state
      final selectionStart = model.validateRange(modelState.selectionStart);
      final isStartValid = modelState.selectionStart.equalsRange(
        selectionStart,
      );
      // The most frequent case is a cursor that selects nothing, where the
      // valid start says the same of the position.
      final position =
          isStartValid && _isCollapsedAt(selectionStart, modelState.position)
          ? modelState.position
          : model.validatePosition(modelState.position);

      final isPositionValid = modelState.position == position;
      if (!isStartValid || !isPositionValid) {
        modelState = SingleCursorState(
          selectionStart,
          modelState.selectionStartKind,
          isStartValid ? modelState.selectionStartLeftoverVisibleColumns : 0,
          position,
          isPositionValid ? modelState.leftoverVisibleColumns : 0,
        );
      }
    } else if (viewState != null) {
      // We only have the view state => compute the model state
      final position = coordinatesConverter.convertViewPositionToModelPosition(
        viewState.position,
      );
      final cursor = Range.fromPositions(position);
      // Where nothing is selected and the place is valid, the start is the same
      // place. In the middle of a surrogate pair a range moves in another way.
      final isCursor =
          _isCollapsedAt(viewState.selectionStart, viewState.position) &&
          model.validateRange(cursor).equalsRange(cursor);
      modelState = SingleCursorState(
        isCursor
            ? cursor
            : model.validateRange(
                coordinatesConverter.convertViewRangeToModelRange(
                  viewState.selectionStart,
                ),
              ),
        viewState.selectionStartKind,
        viewState.selectionStartLeftoverVisibleColumns,
        isCursor ? position : model.validatePosition(position),
        viewState.leftoverVisibleColumns,
      );
    } else {
      return;
    }

    final Range viewSelectionStart;
    final Position viewPosition;
    if (viewState == null) {
      // We only have the model state => compute the view state
      viewPosition = coordinatesConverter.convertModelPositionToViewPosition(
        modelState.position,
      );
      viewSelectionStart =
          _isCollapsedAt(modelState.selectionStart, modelState.position)
          ? Range.fromPositions(viewPosition)
          : Range.fromPositions(
              coordinatesConverter.convertModelPositionToViewPosition(
                modelState.selectionStart.startPosition,
              ),
              coordinatesConverter.convertModelPositionToViewPosition(
                modelState.selectionStart.endPosition,
              ),
            );
    } else {
      // Validate new view state
      viewPosition = coordinatesConverter.validateViewPosition(
        viewState.position,
        modelState.position,
      );
      viewSelectionStart =
          _isCollapsedAt(viewState.selectionStart, viewState.position) &&
              _isCollapsedAt(modelState.selectionStart, modelState.position)
          ? Range.fromPositions(viewPosition)
          : coordinatesConverter.validateViewRange(
              viewState.selectionStart,
              modelState.selectionStart,
            );
    }

    _modelState = modelState;
    _viewState = SingleCursorState(
      viewSelectionStart,
      modelState.selectionStartKind,
      modelState.selectionStartLeftoverVisibleColumns,
      viewPosition,
      modelState.leftoverVisibleColumns,
    );

    _updateTrackedRange(context);
  }
}
