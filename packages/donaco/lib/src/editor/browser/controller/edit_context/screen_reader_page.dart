import '../../../common/core/position.dart';
import '../../../common/core/selection.dart';
import '../../../common/view_model/view_model_impl.dart';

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
  required final Position _start,

  /// Where it goes on behind the sign for what is left out of a long selection.
  final ({int offset, Position start})? _rest,
}) {
  /// The page of [linesPerPage] lines of the view around [selection], which is in
  /// the view too. A selection over several pages has the first and the last one.
  /// Lines that are folded are in the text, and do not count.
  ///
  /// Not more than [maximumLength] characters are there on each side of the
  /// selection, and at each end of a long one, but for one more where a character
  /// of two halves is cut. Where a line ends with CRLF it can be up to a half less,
  /// as the limit counts both.
  factory of(
    ViewModel viewModel,
    Selection selection, {
    required int linesPerPage,
    int? maximumLength,
  }) {
    final model = viewModel.model;
    // A place in the view cannot be in what is folded, but a cut can.
    Position inText(Position position) => viewModel.coordinatesConverter
        .convertViewPositionToModelPosition(position);
    String read(Position start, Position end) =>
        model.getValueInRange(.fromPositions(start, end), .lf);
    int lengthOf(Position start, Position end) =>
        model.getValueLengthInRange(.fromPositions(start, end), .lf);
    bool isTooLong(Position start, Position end) =>
        maximumLength != null && lengthOf(start, end) > maximumLength;

    // Not within a character or CRLF, where what is read would begin elsewhere.
    Position cut(Position position, int length) =>
        model.validatePosition(model.modifyPosition(position, length));

    int firstLineOfPage(int lineNumber) =>
        (lineNumber - 1) ~/ linesPerPage * linesPerPage + 1;
    final startPage = firstLineOfPage(selection.startLineNumber);
    final endPage = firstLineOfPage(selection.endLineNumber);
    final selectionStart = inText(selection.startPosition);
    final selectionEnd = inText(selection.endPosition);

    var start = inText(Position(startPage, 1));
    if (isTooLong(start, selectionStart)) {
      start = cut(selectionStart, -maximumLength!);
    }
    final lineCount = viewModel.lineCount;
    var end = inText(
      endPage + linesPerPage <= lineCount
          ? Position(endPage + linesPerPage, 1)
          : Position(lineCount, viewModel.getLineMaxColumn(lineCount)),
    );
    if (isTooLong(selectionEnd, end)) {
      end = cut(selectionEnd, maximumLength!);
    }

    // The part of the selection that is left out.
    (Position, Position)? gap;
    if (endPage - startPage > linesPerPage) {
      var gapStart = inText(Position(startPage + linesPerPage, 1));
      var gapEnd = inText(Position(endPage, 1));
      if (isTooLong(selectionStart, gapStart)) {
        gapStart = cut(selectionStart, maximumLength!);
      }
      if (isTooLong(gapEnd, selectionEnd)) {
        gapEnd = cut(selectionEnd, -maximumLength!);
      }
      gap = (gapStart, gapEnd);
    } else if (maximumLength != null &&
        lengthOf(selectionStart, selectionEnd) > 2 * maximumLength) {
      gap = (
        cut(selectionStart, maximumLength),
        cut(selectionEnd, -maximumLength),
      );
    }

    final String text;
    ({int offset, Position start})? rest;
    if (gap case (final gapStart, final gapEnd)) {
      final first = '${read(start, gapStart)}$_leftOut';
      text = '$first${read(gapEnd, end)}';
      rest = (offset: first.length, start: gapEnd);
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

  static const _leftOut = '…';

  /// The selection in the text of the editor between two offsets of [this.text],
  /// for a screen reader that moves the cursor itself.
  Selection selectionBetween(int anchorOffset, int cursorOffset) =>
      .fromPositions(_positionAt(anchorOffset), _positionAt(cursorOffset));

  Position _positionAt(int offset) {
    offset = offset.clamp(0, text.length);
    final (offset: from, :start) = switch (_rest) {
      final rest? when offset >= rest.offset => rest,
      _ => (offset: 0, start: _start),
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
