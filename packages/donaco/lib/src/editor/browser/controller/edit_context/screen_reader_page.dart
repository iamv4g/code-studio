import '../../../common/core/position.dart';
import '../../../common/core/selection.dart';
import '../../../common/view_model/view_model_impl.dart';

/// More on one side of the cursor, or at one end of a long selection, is not told: the
/// system gets all of it for each letter.
const _kMostAtOnce = 25000;

/// The part of the text that a screen reader gets, and what is selected in it.
///
/// It is the page in which the selection is. Pages are counted from the start of
/// the text, so that a cursor that moves within one changes nothing but the
/// selection, unless the length has a limit. A line ends with `\n`.
class const ScreenReaderPage._(
  final String text, {

  /// Where the selection begins, which is behind [cursorOffset] when the user has
  /// selected backwards.
  required final int anchorOffset,
  required final int cursorOffset,

  /// Where [text] begins in the text of the editor.
  required final Position start,

  /// Where it goes on behind the sign for what is left out of a long selection.
  final ({int offset, Position start})? _rest,
}) {
  /// As much of [viewModel] as a screen reader gets at once: the page of
  /// [linesPerPage] lines where the cursor is, or only the lines of the selection.
  factory ofCursor(ViewModel viewModel, {required int? linesPerPage}) => .of(
    viewModel,
    viewModel.primaryCursorState.viewState.selection,
    modelSelection: viewModel.selection,
    linesPerPage: linesPerPage,
    maximumLength: _kMostAtOnce,
    lengthStep: _kMostAtOnce ~/ 2,
  );

  /// The page of [linesPerPage] lines of the view around [selection], which is in
  /// the view too. A selection over several pages has the first and the last one.
  /// Lines that are folded are in the text, and do not count. Behind the last line
  /// that is shown there are none.
  ///
  /// Without [linesPerPage] it is all lines of the selection, without the line break
  /// behind them.
  ///
  /// Not more than [maximumLength] characters are there on each side of the
  /// selection, and at each end of a long one, but for one more where a character
  /// of two halves is cut. CRLF counts as two.
  ///
  /// What is left out on each side is a multiple of [lengthStep], which is not more
  /// than [maximumLength]. So a cursor that moves less mostly leaves the text as it
  /// is, and the text then has up to so many characters less.
  ///
  /// [modelSelection] is the selection in the text of the editor, for a cursor that
  /// is in a folded line: the view has it elsewhere.
  factory of(
    ViewModel viewModel,
    Selection selection, {
    required int? linesPerPage,
    int? maximumLength,
    int lengthStep = 1,
    Selection? modelSelection,
  }) {
    final model = viewModel.model;
    // A place in the view cannot be in what is folded, but a cut can.
    Position inText(Position position) => viewModel.coordinatesConverter
        .convertViewPositionToModelPosition(position);
    String read(Position start, Position end) =>
        model.getValueInRange(.fromPositions(start, end), .lf);
    int lengthOf(Position start, Position end) =>
        model.getValueLengthInRange(.fromPositions(start, end), .lf);
    int measure(Position start, Position end) =>
        model.getValueLengthInRange(.fromPositions(start, end));
    bool isTooLong(Position start, Position end) =>
        maximumLength != null && measure(start, end) > maximumLength;
    // Counted from the end of the page, which stays where it is.
    int lengthToLeaveOut(Position start, Position end) =>
        ((measure(start, end) - maximumLength!) / lengthStep).ceil() *
        lengthStep;

    // Not within a character or CRLF, where what is read would begin elsewhere.
    Position cut(Position position, int length) =>
        model.validatePosition(model.modifyPosition(position, length));

    final pageSize = linesPerPage ?? 1;
    int firstLineOfPage(int lineNumber) =>
        (lineNumber - 1) ~/ pageSize * pageSize + 1;
    final startPage = firstLineOfPage(selection.startLineNumber);
    final endPage = firstLineOfPage(selection.endLineNumber);
    final selectionStart =
        modelSelection?.startPosition ?? inText(selection.startPosition);
    final selectionEnd =
        modelSelection?.endPosition ?? inText(selection.endPosition);

    // In a folded line the selection can be beyond the page of the view.
    Position first(Position a, Position b) => b.isBefore(a) ? b : a;
    Position last(Position a, Position b) => a.isBefore(b) ? b : a;

    var start = first(inText(Position(startPage, 1)), selectionStart);
    if (isTooLong(start, selectionStart)) {
      start = cut(start, lengthToLeaveOut(start, selectionStart));
    }
    final lineCount = viewModel.lineCount;
    final lastLine = linesPerPage == null ? endPage : lineCount;
    var end = last(
      inText(
        linesPerPage != null && endPage + linesPerPage <= lineCount
            ? Position(endPage + linesPerPage, 1)
            : Position(lastLine, viewModel.getLineMaxColumn(lastLine)),
      ),
      selectionEnd,
    );
    if (isTooLong(selectionEnd, end)) {
      end = cut(end, -lengthToLeaveOut(selectionEnd, end));
    }

    // The part of the selection that is left out.
    (Position, Position)? gap;
    if (linesPerPage != null && endPage - startPage > linesPerPage) {
      var gapStart = last(
        inText(Position(startPage + linesPerPage, 1)),
        selectionStart,
      );
      var gapEnd = first(inText(Position(endPage, 1)), selectionEnd);
      if (isTooLong(selectionStart, gapStart)) {
        gapStart = cut(selectionStart, maximumLength!);
      }
      if (isTooLong(gapEnd, selectionEnd)) {
        gapEnd = cut(selectionEnd, -maximumLength!);
      }
      gap = (gapStart, gapEnd);
    } else if (maximumLength != null &&
        measure(selectionStart, selectionEnd) > 2 * maximumLength) {
      gap = (
        cut(selectionStart, maximumLength),
        cut(selectionEnd, -maximumLength),
      );
    }

    final String text;
    ({int offset, Position start})? rest;
    if (gap case (final gapStart, final gapEnd)) {
      final head = '${read(start, gapStart)}$_leftOut';
      text = '$head${read(gapEnd, end)}';
      rest = (offset: head.length, start: gapEnd);
    } else {
      text = read(start, end);
    }
    final from = lengthOf(start, selectionStart);
    final to = text.length - lengthOf(selectionEnd, end);
    final isForward = selection.direction == .ltr;
    return ._(
      text,
      anchorOffset: isForward ? from : to,
      cursorOffset: isForward ? to : from,
      start: start,
      rest: rest,
    );
  }

  /// Whether each offset of [other] is the same place here. What is selected can be
  /// another part.
  bool isSameAs(ScreenReaderPage other) =>
      text == other.text && start == other.start && _rest == other._rest;

  /// Where in [text] the sign is for what is left out of the selection, or null.
  int? get gapOffset => switch (_rest) {
    final rest? => rest.offset - _leftOut.length,
    null => null,
  };

  static const _leftOut = '…';

  /// The selection in the text of the editor between two offsets of [this.text],
  /// for a screen reader that moves the cursor itself.
  Selection selectionBetween(int anchorOffset, int cursorOffset) =>
      .fromPositions(_positionAt(anchorOffset), _positionAt(cursorOffset));

  Position _positionAt(int offset) {
    offset = offset.clamp(0, text.length);
    final (offset: from, :start) = switch (_rest) {
      final rest? when offset >= rest.offset => rest,
      _ => (offset: 0, start: this.start),
    };
    var Position(:lineNumber, :column) = start;
    var lineStart = from;
    for (
      var next = text.indexOf('\n', from);
      next >= 0 && next < offset;
      next = text.indexOf('\n', lineStart)
    ) {
      lineNumber++;
      column = 1;
      lineStart = next + 1;
    }
    return Position(lineNumber, column + offset - lineStart);
  }
}
