import 'dart:math' as math;

import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import '../model.dart';
import '../view_model.dart';
import 'cursor_move_operations.dart';
import 'cursor_word_operations.dart';

/// Where a cursor goes. The names are those of the settings.
enum CursorMoveDirection {
  left,
  right,
  up,
  down,

  prevBlankLine,
  nextBlankLine,

  wrappedLineStart,
  wrappedLineFirstNonWhitespaceCharacter,
  wrappedLineColumnCenter,
  wrappedLineEnd,
  wrappedLineLastNonWhitespaceCharacter,

  // Only the primary cursor goes to the first three, and the others are gone.
  viewPortTop,
  viewPortCenter,
  viewPortBottom,

  /// Into the part of the text that can be seen, if the cursor is not there.
  viewPortIfOutside,
}

/// What a move counts. A direction to which a unit does not apply ignores it.
enum CursorMoveUnit {
  line,
  wrappedLine,
  character,

  /// Half of the length of the line in the view, however many are asked for.
  halfLine,

  /// A line of the text, where everything that is folded away is passed over.
  foldedLine,
}

/// How to move the cursors.
class const CursorMoveArguments({
  required final CursorMoveDirection to,

  /// Null is characters, or lines of the text.
  final CursorMoveUnit? by,

  /// How many units, or for the top and the bottom which line from there.
  final int value = 1,
  final bool select = false,

  /// Whether the move is not to be added to the history of the navigation.
  final bool noHistory = false,
});

/// Finds where the cursors of [viewModel] go. It changes nothing.
///
/// It is for one command: it keeps what it reads of the view.
class CursorMoveCommands(final ICursorViewModel viewModel) {
  final ITextModel _model = viewModel.model;
  final MoveOperations _inText = MoveOperations(
    viewModel.cursorConfig,
    viewModel.model,
  );
  final MoveOperations _inView = MoveOperations(
    viewModel.cursorConfig,
    viewModel,
  );

  /// Each cursor, and one more in the line below it. With [useLogicalLine] that
  /// is a line of the text, not of the view.
  List<PartialCursorState> addCursorDown(
    List<CursorState> cursors, {
    required bool useLogicalLine,
  }) => [
    for (final cursor in cursors) ...[
      cursor,
      useLogicalLine
          ? PartialModelCursorState(_inText.translateDown(cursor.modelState))
          : PartialViewCursorState(_inView.translateDown(cursor.viewState)),
    ],
  ];

  /// See [addCursorDown].
  List<PartialCursorState> addCursorUp(
    List<CursorState> cursors, {
    required bool useLogicalLine,
  }) => [
    for (final cursor in cursors) ...[
      cursor,
      useLogicalLine
          ? PartialModelCursorState(_inText.translateUp(cursor.modelState))
          : PartialViewCursorState(_inView.translateUp(cursor.viewState)),
    ],
  ];

  /// Moves to the start of the line in the view, and from there to that of the
  /// line in the text.
  PartialCursorState moveToBeginningOfLine(
    CursorState cursor, {
    required bool inSelectionMode,
  }) {
    final Position(:lineNumber, :column) = cursor.viewState.position;
    final isFirstLineOfWrappedLine =
        column == cursor.modelState.position.column;
    final isBeginningOfViewLine =
        column == viewModel.getLineFirstNonWhitespaceColumn(lineNumber);

    return !isFirstLineOfWrappedLine && !isBeginningOfViewLine
        ? PartialViewCursorState(
            _inView.moveToBeginningOfLine(
              cursor.viewState,
              inSelectionMode: inSelectionMode,
            ),
          )
        : PartialModelCursorState(
            _inText.moveToBeginningOfLine(
              cursor.modelState,
              inSelectionMode: inSelectionMode,
            ),
          );
  }

  /// Moves to the end of the line in the view, and from there to that of the
  /// line in the text. See [MoveOperations.moveToEndOfLine] on [sticky].
  PartialCursorState moveToEndOfLine(
    CursorState cursor, {
    required bool inSelectionMode,
    required bool sticky,
  }) {
    final viewPosition = cursor.viewState.position;
    final untilEndOfViewLine =
        viewModel.getLineMaxColumn(viewPosition.lineNumber) -
        viewPosition.column;
    final position = cursor.modelState.position;
    final untilEndOfLine =
        _model.getLineMaxColumn(position.lineNumber) - position.column;

    return untilEndOfViewLine == 0 || untilEndOfViewLine == untilEndOfLine
        ? PartialModelCursorState(
            _inText.moveToEndOfLine(
              cursor.modelState,
              inSelectionMode: inSelectionMode,
              sticky: sticky,
            ),
          )
        : PartialViewCursorState(
            _inView.moveToEndOfLine(
              cursor.viewState,
              inSelectionMode: inSelectionMode,
              sticky: sticky,
            ),
          );
  }

  /// Selects the lines of the selection, and one more each time.
  PartialCursorState expandLineSelection(CursorState cursor) {
    final selection = cursor.modelState.selection;
    return PartialModelCursorState(
      SingleCursorState(
        Range.fromPositions(Position(selection.startLineNumber, 1)),
        .simple,
        0,
        _startOfLineAfter(_model, selection.endLineNumber),
        0,
      ),
    );
  }

  /// The end of the text, if [lineNumber] is the last line.
  static Position _startOfLineAfter(ICursorSimpleModel model, int lineNumber) {
    final lineCount = model.lineCount;
    return lineNumber < lineCount
        ? Position(lineNumber + 1, 1)
        : Position(lineCount, model.getLineMaxColumn(lineCount));
  }

  PartialCursorState moveToBeginningOfBuffer(
    CursorState cursor, {
    required bool inSelectionMode,
  }) => PartialModelCursorState(
    _inText.moveToBeginningOfBuffer(
      cursor.modelState,
      inSelectionMode: inSelectionMode,
    ),
  );

  PartialCursorState moveToEndOfBuffer(
    CursorState cursor, {
    required bool inSelectionMode,
  }) => PartialModelCursorState(
    _inText.moveToEndOfBuffer(
      cursor.modelState,
      inSelectionMode: inSelectionMode,
    ),
  );

  PartialCursorState selectAll() {
    final lineCount = _model.lineCount;
    return PartialModelCursorState(
      SingleCursorState(
        const Range(1, 1, 1, 1),
        .simple,
        0,
        Position(lineCount, _model.getLineMaxColumn(lineCount)),
        0,
      ),
    );
  }

  /// The place in the view of [position], which has to be valid. More than one
  /// can stand for it, and [viewPosition] is the one that the user means.
  Position _viewPositionOf(Position position, Position? viewPosition) {
    final converter = viewModel.coordinatesConverter;
    return viewPosition == null
        ? converter.convertModelPositionToViewPosition(position)
        : converter.validateViewPosition(viewPosition, position);
  }

  /// Selects the line at [position], or in selection mode everything from the
  /// line where the selection of [cursor] started to the one at [position].
  PartialCursorState line(
    CursorState cursor,
    Position position, {
    required bool inSelectionMode,
    Position? viewPosition,
  }) {
    position = _model.validatePosition(position);

    if (!inSelectionMode) {
      // Entering line selection for the first time
      final end = _startOfLineAfter(_model, position.lineNumber);
      return PartialModelCursorState(
        SingleCursorState(
          Range.fromPositions(Position(position.lineNumber, 1), end),
          .line,
          0,
          end,
          0,
        ),
      );
    }

    // Continuing line selection
    PartialCursorState selectTo(Position end) => PartialViewCursorState(
      cursor.viewState.move(
        end.lineNumber,
        end.column,
        0,
        inSelectionMode: true,
      ),
    );

    final Range(:startLineNumber, :endPosition) =
        cursor.modelState.selectionStart;
    if (position.lineNumber == startLineNumber) {
      return PartialModelCursorState(
        cursor.modelState.move(
          endPosition.lineNumber,
          endPosition.column,
          0,
          inSelectionMode: true,
        ),
      );
    }
    final viewLineNumber = _viewPositionOf(position, viewPosition).lineNumber;
    return selectTo(
      position.lineNumber < startLineNumber
          ? Position(viewLineNumber, 1)
          : _startOfLineAfter(viewModel, viewLineNumber),
    );
  }

  /// Selects the word at [position]; see [WordOperations.word].
  PartialCursorState word(
    CursorState cursor,
    Position position, {
    required bool inSelectionMode,
  }) {
    final config = viewModel.cursorConfig;
    return PartialModelCursorState(
      WordOperations(
        .forSeparators(config.wordSeparators, config.wordSegmenterLocales),
        _model,
      ).word(
        cursor.modelState,
        _model.validatePosition(position),
        inSelectionMode: inSelectionMode,
      ),
    );
  }

  PartialCursorState cancelSelection(CursorState cursor) {
    if (!cursor.modelState.hasSelection) {
      return cursor;
    }
    final position = cursor.viewState.position;
    return PartialViewCursorState(
      SingleCursorState(Range.fromPositions(position), .simple, 0, position, 0),
    );
  }

  /// Moves to [position]. In selection mode a selection of words or lines grows
  /// by words or lines.
  PartialCursorState moveTo(
    CursorState cursor,
    Position position, {
    required bool inSelectionMode,
    Position? viewPosition,
  }) {
    if (inSelectionMode) {
      switch (cursor.modelState.selectionStartKind) {
        case .word:
          return word(cursor, position, inSelectionMode: true);
        case .line:
          return line(
            cursor,
            position,
            inSelectionMode: true,
            viewPosition: viewPosition,
          );
        case .simple:
      }
    }
    final target = _viewPositionOf(
      _model.validatePosition(position),
      viewPosition,
    );
    return PartialViewCursorState(
      cursor.viewState.move(
        target.lineNumber,
        target.column,
        0,
        inSelectionMode: inSelectionMode,
      ),
    );
  }

  /// Moves [cursors] as [arguments] say. There can be fewer afterwards; see
  /// [CursorMoveDirection.viewPortTop].
  List<PartialCursorState> move(
    List<CursorState> cursors,
    CursorMoveArguments arguments,
  ) {
    final CursorMoveArguments(:value, select: inSelectionMode) = arguments;

    List<PartialCursorState> inView(
      SingleCursorState Function(SingleCursorState state) move,
    ) => [
      for (final cursor in cursors)
        PartialViewCursorState(move(cursor.viewState)),
    ];
    List<PartialCursorState> inText(
      SingleCursorState Function(SingleCursorState state) move,
    ) => [
      for (final cursor in cursors)
        PartialModelCursorState(move(cursor.modelState)),
    ];
    // To another column of the same line in the view.
    List<PartialCursorState> toColumn(int Function(int lineNumber) columnOf) =>
        inView((state) {
          final lineNumber = state.position.lineNumber;
          return state.move(
            lineNumber,
            columnOf(lineNumber),
            0,
            inSelectionMode: inSelectionMode,
          );
        });
    // The primary cursor alone, to where the text of a line starts. There is no
    // such line if only the middle of the last line can be seen, or if the
    // value is negative. Upstream throws then.
    List<PartialCursorState> toLine(int lineNumber) {
      lineNumber = lineNumber.clamp(1, _model.lineCount);
      return [
        PartialModelCursorState(
          cursors.first.modelState.move(
            lineNumber,
            _model.getLineFirstNonWhitespaceColumn(lineNumber),
            0,
            inSelectionMode: inSelectionMode,
          ),
        ),
      ];
    }

    return switch ((arguments.to, arguments.by)) {
      (.left, .halfLine) => inView(
        (state) => _inView.moveLeft(
          state,
          _halfLengthOf(state.position.lineNumber),
          inSelectionMode: inSelectionMode,
        ),
      ),
      (.right, .halfLine) => inView(
        (state) => _inView.moveRight(
          state,
          _halfLengthOf(state.position.lineNumber),
          inSelectionMode: inSelectionMode,
        ),
      ),
      (.left, _) => inView(
        (state) => _isRtl(state)
            ? _inView.moveRight(state, value, inSelectionMode: inSelectionMode)
            : _inView.moveLeft(state, value, inSelectionMode: inSelectionMode),
      ),
      (.right, _) => inView(
        (state) => _isRtl(state)
            ? _inView.moveLeft(state, value, inSelectionMode: inSelectionMode)
            : _inView.moveRight(state, value, inSelectionMode: inSelectionMode),
      ),

      (.up, .wrappedLine) => inView(
        (state) =>
            _inView.moveUp(state, value, inSelectionMode: inSelectionMode),
      ),
      (.down, .wrappedLine) => inView(
        (state) =>
            _inView.moveDown(state, value, inSelectionMode: inSelectionMode),
      ),
      (.up || .down, .foldedLine) => _moveByFoldedLines(cursors, arguments),
      (.up, _) => inText(
        (state) =>
            _inText.moveUp(state, value, inSelectionMode: inSelectionMode),
      ),
      (.down, _) => inText(
        (state) =>
            _inText.moveDown(state, value, inSelectionMode: inSelectionMode),
      ),

      (.prevBlankLine, .wrappedLine) => inView(
        (state) => _inView.moveToPrevBlankLine(
          state,
          inSelectionMode: inSelectionMode,
        ),
      ),
      (.prevBlankLine, _) => inText(
        (state) => _inText.moveToPrevBlankLine(
          state,
          inSelectionMode: inSelectionMode,
        ),
      ),
      (.nextBlankLine, .wrappedLine) => inView(
        (state) => _inView.moveToNextBlankLine(
          state,
          inSelectionMode: inSelectionMode,
        ),
      ),
      (.nextBlankLine, _) => inText(
        (state) => _inText.moveToNextBlankLine(
          state,
          inSelectionMode: inSelectionMode,
        ),
      ),

      (.wrappedLineStart, _) => toColumn(viewModel.getLineMinColumn),
      (.wrappedLineFirstNonWhitespaceCharacter, _) => toColumn(
        viewModel.getLineFirstNonWhitespaceColumn,
      ),
      (.wrappedLineColumnCenter, _) => toColumn(
        (lineNumber) => _half(
          viewModel.getLineMinColumn(lineNumber) +
              viewModel.getLineMaxColumn(lineNumber),
        ),
      ),
      (.wrappedLineEnd, _) => toColumn(viewModel.getLineMaxColumn),
      (.wrappedLineLastNonWhitespaceCharacter, _) => toColumn(
        viewModel.getLineLastNonWhitespaceColumn,
      ),

      (.viewPortTop, _) => toLine(
        math.min(
          _visibleRange.endLineNumber,
          _firstVisibleLineNumber + value - 1,
        ),
      ),
      (.viewPortBottom, _) => toLine(
        math.max(
          _firstVisibleLineNumber,
          _visibleRange.endLineNumber - value + 1,
        ),
      ),
      (.viewPortCenter, _) => toLine(
        _half(_visibleRange.startLineNumber + _visibleRange.endLineNumber),
      ),
      (.viewPortIfOutside, _) => [
        for (final cursor in cursors)
          findPositionInViewportIfOutside(
            cursor,
            viewModel.completelyVisibleViewRange,
            inSelectionMode: inSelectionMode,
          ),
      ],
    };
  }

  /// Half of a number that is not negative, rounded up.
  static int _half(int value) => (value + 1) ~/ 2;

  int _halfLengthOf(int viewLineNumber) =>
      _half(viewModel.getLineMaxColumn(viewLineNumber) - 1);

  bool _isRtl(SingleCursorState viewState) =>
      viewModel.getTextDirection(viewState.position.lineNumber) == .rtl;

  /// What can be seen, as a range in the text.
  late final Range _visibleRange = viewModel.coordinatesConverter
      .convertViewRangeToModelRange(viewModel.completelyVisibleViewRange);

  /// The first line whose start can be seen.
  int get _firstVisibleLineNumber {
    final Range(:startLineNumber, :startColumn) = _visibleRange;
    return startColumn == _model.getLineMinColumn(startLineNumber)
        ? startLineNumber
        : startLineNumber + 1;
  }

  /// Moves [cursor] to the nearest line of [visibleViewRange], if it is in none
  /// of them. The last line of the range does not count.
  PartialCursorState findPositionInViewportIfOutside(
    CursorState cursor,
    Range visibleViewRange, {
    required bool inSelectionMode,
  }) {
    final viewState = cursor.viewState;
    final viewLineNumber = viewState.position.lineNumber;
    final lastLineNumber = visibleViewRange.endLineNumber - 1;

    final int newViewLineNumber;
    if (viewLineNumber > lastLineNumber) {
      newViewLineNumber = lastLineNumber;
    } else if (viewLineNumber < visibleViewRange.startLineNumber) {
      newViewLineNumber = visibleViewRange.startLineNumber;
    } else {
      return cursor;
    }
    final position = _inView.vertical(
      viewState.position,
      viewState.leftoverVisibleColumns,
      newViewLineNumber,
      allowMoveOnEdgeLine: false,
    );
    return PartialViewCursorState(
      viewState.move(
        position.lineNumber,
        position.column,
        position.leftoverVisibleColumns,
        inSelectionMode: inSelectionMode,
      ),
    );
  }

  /// Moves by lines of the text, where everything that is folded away is one
  /// step with the line after it.
  List<PartialCursorState> _moveByFoldedLines(
    List<CursorState> cursors,
    CursorMoveArguments arguments,
  ) {
    final CursorMoveArguments(:value, select: inSelectionMode) = arguments;
    final isDown = arguments.to == .down;
    final hiddenAreas = viewModel.hiddenAreas;

    SingleCursorState move(SingleCursorState state) {
      final Selection(:startLineNumber, :endLineNumber) = state.selection;
      final lineNumber = state.hasSelection && !inSelectionMode
          ? (isDown ? endLineNumber : startLineNumber)
          : state.position.lineNumber;
      if (isDown) {
        final target = _targetFoldedDown(lineNumber, value, hiddenAreas);
        return target == lineNumber
            ? state
            : _inText.moveDown(
                state,
                target - lineNumber,
                inSelectionMode: inSelectionMode,
              );
      }
      final target = _targetFoldedUp(lineNumber, value, hiddenAreas);
      return target == lineNumber
          ? state
          : _inText.moveUp(
              state,
              lineNumber - target,
              inSelectionMode: inSelectionMode,
            );
    }

    return [
      for (final cursor in cursors)
        PartialModelCursorState(move(cursor.modelState)),
    ];
  }

  /// The line [count] steps below [line]. It stays on the last one that is not
  /// folded away.
  int _targetFoldedDown(int line, int count, List<Range> hiddenAreas) {
    final lineCount = _model.lineCount;
    var i = 0;
    for (var step = 0; step < count && line < lineCount; step++) {
      var candidate = line + 1;
      while (i < hiddenAreas.length &&
          hiddenAreas[i].endLineNumber < candidate) {
        i++;
      }
      if (i < hiddenAreas.length &&
          hiddenAreas[i].startLineNumber <= candidate) {
        candidate = hiddenAreas[i].endLineNumber + 1;
      }
      if (candidate > lineCount) {
        // A fold reaches the end of the text.
        break;
      }
      line = candidate;
    }
    return line;
  }

  /// See [_targetFoldedDown].
  static int _targetFoldedUp(int line, int count, List<Range> hiddenAreas) {
    var i = hiddenAreas.length - 1;
    for (var step = 0; step < count && line > 1; step++) {
      var candidate = line - 1;
      while (i >= 0 && hiddenAreas[i].startLineNumber > candidate) {
        i--;
      }
      if (i >= 0 && hiddenAreas[i].endLineNumber >= candidate) {
        candidate = hiddenAreas[i].startLineNumber - 1;
      }
      if (candidate < 1) {
        // A fold reaches the start of the text.
        break;
      }
      line = candidate;
    }
    return line;
  }
}
