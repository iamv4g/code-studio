import '../../../common/coordinates_converter.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/view_model/screen_reader_simple_model.dart';

/// The part of the text that a screen reader gets, and what is selected in it.
///
/// It is the page in which the selection is. Pages are counted from the start of
/// the text, so that a cursor that moves within one changes nothing but the
/// selection. A line ends with `\n`.
class const ScreenReaderPage._(
  final String text, {

  /// Where the selection begins, which is behind [cursorOffset] when the user has
  /// selected backwards.
  required final int anchorOffset,
  required final int cursorOffset,

  /// Where [text] begins in the lines of the view.
  required final Position _start,

  /// Where it goes on behind the sign for what is left out of a long selection.
  final ({int offset, Position start})? _rest,
}) {
  /// The page of [linesPerPage] lines of the view around [selection], which is in
  /// the view too. A selection over several pages has the first and the last one.
  ///
  /// Not more than [maximumLength] characters are there on each side of the
  /// selection, and at each end of a long one.
  factory of(
    ISimpleModel model,
    Selection selection, {
    required int linesPerPage,
    int? maximumLength,
  }) {
    int firstLineOfPage(int lineNumber) =>
        (lineNumber - 1) ~/ linesPerPage * linesPerPage + 1;
    int lengthOf(Position start, Position end) =>
        model.getValueLengthInRange(.fromPositions(start, end), .lf);
    bool isTooLong(Position start, Position end) =>
        maximumLength != null && lengthOf(start, end) > maximumLength;

    final Selection(startPosition: selectionStart, endPosition: selectionEnd) =
        selection;
    final startPage = firstLineOfPage(selection.startLineNumber);
    final endPage = firstLineOfPage(selection.endLineNumber);

    var start = Position(startPage, 1);
    if (isTooLong(start, selectionStart)) {
      start = model.modifyPosition(selectionStart, -maximumLength!);
    }
    final lineCount = model.lineCount;
    var end = endPage + linesPerPage <= lineCount
        ? Position(endPage + linesPerPage, 1)
        : Position(lineCount, model.getLineMaxColumn(lineCount));
    if (isTooLong(selectionEnd, end)) {
      end = model.modifyPosition(selectionEnd, maximumLength!);
    }

    // The part of the selection that is left out.
    Range? gap;
    if (endPage - startPage > linesPerPage) {
      var gapStart = Position(startPage + linesPerPage, 1);
      var gapEnd = Position(endPage, 1);
      if (isTooLong(selectionStart, gapStart)) {
        gapStart = model.modifyPosition(selectionStart, maximumLength!);
      }
      if (isTooLong(gapEnd, selectionEnd)) {
        gapEnd = model.modifyPosition(selectionEnd, -maximumLength!);
      }
      gap = .fromPositions(gapStart, gapEnd);
    } else if (maximumLength != null &&
        lengthOf(selectionStart, selectionEnd) > 2 * maximumLength) {
      gap = .fromPositions(
        model.modifyPosition(selectionStart, maximumLength),
        model.modifyPosition(selectionEnd, -maximumLength),
      );
    }

    final String text;
    ({int offset, Position start})? rest;
    if (gap == null) {
      text = model.getValueInRange(.fromPositions(start, end), .lf);
    } else {
      final first = model.getValueInRange(
        .fromPositions(start, gap.startPosition),
        .lf,
      );
      text =
          '$first$_leftOut'
          '${model.getValueInRange(.fromPositions(gap.endPosition, end), .lf)}';
      rest = (offset: first.length + _leftOut.length, start: gap.endPosition);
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

  static const _leftOut = '…';

  /// The selection of the text between two offsets of [this.text], for a screen
  /// reader that moves the cursor itself.
  Selection selectionBetween(
    int anchorOffset,
    int cursorOffset,
    ICoordinatesConverter converter,
  ) => .fromPositions(
    _positionAt(anchorOffset, converter),
    _positionAt(cursorOffset, converter),
  );

  Position _positionAt(int offset, ICoordinatesConverter converter) {
    offset = offset.clamp(0, text.length);
    final (offset: from, :start) = switch (_rest) {
      final rest? when offset >= rest.offset => rest,
      _ => (offset: 0, start: _start),
    };
    // The text of the view has all that is folded, and no line ends where one is
    // only wrapped. So the lines are counted in the text itself.
    var Position(:lineNumber, :column) = converter
        .convertViewPositionToModelPosition(start);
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
