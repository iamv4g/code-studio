// Upstream: src/vs/editor/test/common/viewLayout/linesLayout.test.ts
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

LinesLayout createLayout(
  int lineCount,
  int lineHeight, {
  int paddingTop = 0,
  int paddingBottom = 0,
}) => LinesLayout(
  lineCount,
  defaultLineHeight: lineHeight,
  paddingTop: paddingTop,
  paddingBottom: paddingBottom,
);

WhitespaceId insertWhitespace(
  LinesLayout linesLayout,
  int afterLineNumber,
  int ordinal,
  int height,
  int minWidth,
) {
  late WhitespaceId id;
  linesLayout.changeWhitespace((accessor) {
    id = accessor.insertWhitespace(
      afterLineNumber,
      ordinal: ordinal,
      height: height,
      minWidth: minWidth,
    );
  });
  return id;
}

void changeOneWhitespace(
  LinesLayout linesLayout,
  WhitespaceId id,
  int afterLineNumber,
  int height,
) => linesLayout.changeWhitespace(
  (accessor) => accessor.changeOneWhitespace(
    id,
    afterLineNumber: afterLineNumber,
    height: height,
  ),
);

void removeWhitespace(LinesLayout linesLayout, WhitespaceId id) =>
    linesLayout.changeWhitespace((accessor) => accessor.removeWhitespace(id));

void main() {
  group('Editor ViewLayout - LinesLayout', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('LinesLayout 1', () {
      // Start off with 10 lines
      final linesLayout = createLayout(10, 10);

      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: -
      expect(linesLayout.linesTotalHeight, 100);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 30);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 50);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 60);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 70);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 80);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 90);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(5), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(11), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(29), 3);

      // Add whitespace of height 5px after 2nd line
      insertWhitespace(linesLayout, 2, 0, 5, 0);
      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: a(2,5)
      expect(linesLayout.linesTotalHeight, 105);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 25);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 35);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 45);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(45), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(104), 10);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(105), 10);

      // Add two more whitespaces of height 5px
      insertWhitespace(linesLayout, 3, 0, 5, 0);
      insertWhitespace(linesLayout, 4, 0, 5, 0);
      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: a(2,5), b(3, 5), c(4, 5)
      expect(linesLayout.linesTotalHeight, 115);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 25);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 55);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 65);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(64), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(65), 6);

      expect(
        linesLayout.getVerticalOffsetForWhitespaceIndex(0),
        20,
      ); // 20 -> 25
      expect(
        linesLayout.getVerticalOffsetForWhitespaceIndex(1),
        35,
      ); // 35 -> 40
      expect(linesLayout.getVerticalOffsetForWhitespaceIndex(2), 50);

      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(0), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(19), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(20), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(21), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(22), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(23), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(24), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(25), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(26), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(34), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(35), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(36), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(39), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(40), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(41), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(49), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(50), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(51), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(54), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(55), -1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(1000), -1);
    });

    test('LinesLayout 2', () {
      // Start off with 10 lines and one whitespace after line 2, of height 5
      final linesLayout = createLayout(10, 1);
      final a = insertWhitespace(linesLayout, 2, 0, 5, 0);

      // 10 lines
      // whitespace: - a(2,5)
      expect(linesLayout.linesTotalHeight, 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 7);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 8);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 9);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 11);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 12);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 13);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 14);

      // Change whitespace height
      // 10 lines
      // whitespace: - a(2,10)
      changeOneWhitespace(linesLayout, a, 2, 10);
      expect(linesLayout.linesTotalHeight, 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 12);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 13);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 14);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 19);

      // Change whitespace position
      // 10 lines
      // whitespace: - a(5,10)
      changeOneWhitespace(linesLayout, a, 5, 10);
      expect(linesLayout.linesTotalHeight, 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 4);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 19);

      // Pretend that lines 5 and 6 were deleted
      // 8 lines
      // whitespace: - a(4,10)
      linesLayout.onLinesDeleted(5, 6);
      expect(linesLayout.linesTotalHeight, 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 14);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);

      // Insert two lines at the beginning
      // 10 lines
      // whitespace: - a(6,10)
      linesLayout.onLinesInserted(1, 2);
      expect(linesLayout.linesTotalHeight, 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 4);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 5);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 19);

      // Remove whitespace
      // 10 lines
      removeWhitespace(linesLayout, a);
      expect(linesLayout.linesTotalHeight, 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 4);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 5);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 6);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 7);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 8);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 9);
    });

    test('LinesLayout Padding', () {
      // Start off with 10 lines
      final linesLayout = createLayout(
        10,
        10,
        paddingTop: 15,
        paddingBottom: 20,
      );

      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: -
      expect(linesLayout.linesTotalHeight, 135);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 25);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 35);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 45);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 55);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 65);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 75);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 85);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 95);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 105);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);

      // Add whitespace of height 5px after 2nd line
      insertWhitespace(linesLayout, 2, 0, 5, 0);
      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: a(2,5)
      expect(linesLayout.linesTotalHeight, 140);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 25);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 50);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(39), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(40), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(41), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 4);

      // Add two more whitespaces of height 5px
      insertWhitespace(linesLayout, 3, 0, 5, 0);
      insertWhitespace(linesLayout, 4, 0, 5, 0);
      // lines: [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
      // whitespace: a(2,5), b(3, 5), c(4, 5)
      expect(linesLayout.linesTotalHeight, 150);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 15);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 25);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 55);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 70);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 80);

      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(30), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(39), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(40), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(54), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(55), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(64), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(65), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(69), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(70), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(80), 6);

      expect(
        linesLayout.getVerticalOffsetForWhitespaceIndex(0),
        35,
      ); // 35 -> 40
      expect(
        linesLayout.getVerticalOffsetForWhitespaceIndex(1),
        50,
      ); // 50 -> 55
      expect(linesLayout.getVerticalOffsetForWhitespaceIndex(2), 65);

      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(0), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(34), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(35), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(39), 0);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(40), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(49), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(50), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(54), 1);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(55), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(64), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(65), 2);
      expect(linesLayout.getWhitespaceIndexAtOrAfterVerticalOffset(70), -1);
    });

    test('LinesLayout getLineNumberAtOrAfterVerticalOffset', () {
      final linesLayout = createLayout(10, 1);
      insertWhitespace(linesLayout, 6, 0, 10, 0);

      // 10 lines
      // whitespace: - a(6,10)
      expect(linesLayout.linesTotalHeight, 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 4);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 5);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 19);

      // Do some hit testing
      // line      [1, 2, 3, 4, 5, 6,  7,  8,  9, 10]
      // vertical: [0, 1, 2, 3, 4, 5, 16, 17, 18, 19]
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(-100), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(-1), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 2);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(2), 3);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(3), 4);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(4), 5);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(5), 6);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(6), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(7), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(8), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(11), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(12), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(13), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(14), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(16), 7);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(17), 8);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(18), 9);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 10);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 10);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 10);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(22), 10);
      expect(linesLayout.getLineNumberAtOrAfterVerticalOffset(23), 10);
    });

    test('LinesLayout getCenteredLineInViewport', () {
      final linesLayout = createLayout(10, 1);
      insertWhitespace(linesLayout, 6, 0, 10, 0);

      // 10 lines
      // whitespace: - a(6,10)
      expect(linesLayout.linesTotalHeight, 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 1);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 2);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 3);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 4);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 5);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 16);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 17);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 18);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 19);

      // Find centered line in viewport 1
      // line      [1, 2, 3, 4, 5, 6,  7,  8,  9, 10]
      // vertical: [0, 1, 2, 3, 4, 5, 16, 17, 18, 19]
      expect(linesLayout.getLinesViewportData(0, 1).centeredLineNumber, 1);
      expect(linesLayout.getLinesViewportData(0, 2).centeredLineNumber, 2);
      expect(linesLayout.getLinesViewportData(0, 3).centeredLineNumber, 2);
      expect(linesLayout.getLinesViewportData(0, 4).centeredLineNumber, 3);
      expect(linesLayout.getLinesViewportData(0, 5).centeredLineNumber, 3);
      expect(linesLayout.getLinesViewportData(0, 6).centeredLineNumber, 4);
      expect(linesLayout.getLinesViewportData(0, 7).centeredLineNumber, 4);
      expect(linesLayout.getLinesViewportData(0, 8).centeredLineNumber, 5);
      expect(linesLayout.getLinesViewportData(0, 9).centeredLineNumber, 5);
      expect(linesLayout.getLinesViewportData(0, 10).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 11).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 12).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 13).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 14).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 15).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 16).centeredLineNumber, 6);
      expect(linesLayout.getLinesViewportData(0, 17).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 18).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 19).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 21).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 22).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 23).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 24).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 25).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 26).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 27).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 28).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 29).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 30).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 31).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 32).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(0, 33).centeredLineNumber, 7);

      // Find centered line in viewport 2
      // line      [1, 2, 3, 4, 5, 6,  7,  8,  9, 10]
      // vertical: [0, 1, 2, 3, 4, 5, 16, 17, 18, 19]
      expect(linesLayout.getLinesViewportData(0, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(1, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(2, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(3, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(4, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(5, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(6, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(7, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(8, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(9, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(10, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(11, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(12, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(13, 20).centeredLineNumber, 7);
      expect(linesLayout.getLinesViewportData(14, 20).centeredLineNumber, 8);
      expect(linesLayout.getLinesViewportData(15, 20).centeredLineNumber, 8);
      expect(linesLayout.getLinesViewportData(16, 20).centeredLineNumber, 9);
      expect(linesLayout.getLinesViewportData(17, 20).centeredLineNumber, 9);
      expect(linesLayout.getLinesViewportData(18, 20).centeredLineNumber, 10);
      expect(linesLayout.getLinesViewportData(19, 20).centeredLineNumber, 10);
      expect(linesLayout.getLinesViewportData(20, 23).centeredLineNumber, 10);
      expect(linesLayout.getLinesViewportData(21, 23).centeredLineNumber, 10);
      expect(linesLayout.getLinesViewportData(22, 23).centeredLineNumber, 10);
    });

    test('LinesLayout getLinesViewportData 1', () {
      final linesLayout = createLayout(10, 10);
      insertWhitespace(linesLayout, 6, 0, 100, 0);

      // 10 lines
      // whitespace: - a(6,100)
      expect(linesLayout.linesTotalHeight, 200);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 30);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 50);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 160);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 170);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 180);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 190);

      // viewport 0->50
      var viewportData = linesLayout.getLinesViewportData(0, 50);
      expect(viewportData.startLineNumber, 1);
      expect(viewportData.endLineNumber, 5);
      expect(viewportData.completelyVisibleStartLineNumber, 1);
      expect(viewportData.completelyVisibleEndLineNumber, 5);
      expect(viewportData.relativeVerticalOffset, [0, 10, 20, 30, 40]);

      // viewport 1->51
      viewportData = linesLayout.getLinesViewportData(1, 51);
      expect(viewportData.startLineNumber, 1);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 2);
      expect(viewportData.completelyVisibleEndLineNumber, 5);
      expect(viewportData.relativeVerticalOffset, [0, 10, 20, 30, 40, 50]);

      // viewport 5->55
      viewportData = linesLayout.getLinesViewportData(5, 55);
      expect(viewportData.startLineNumber, 1);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 2);
      expect(viewportData.completelyVisibleEndLineNumber, 5);
      expect(viewportData.relativeVerticalOffset, [0, 10, 20, 30, 40, 50]);

      // viewport 10->60
      viewportData = linesLayout.getLinesViewportData(10, 60);
      expect(viewportData.startLineNumber, 2);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 2);
      expect(viewportData.completelyVisibleEndLineNumber, 6);
      expect(viewportData.relativeVerticalOffset, [10, 20, 30, 40, 50]);

      // viewport 50->100
      viewportData = linesLayout.getLinesViewportData(50, 100);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 6);
      expect(viewportData.relativeVerticalOffset, [50]);

      // viewport 60->110
      viewportData = linesLayout.getLinesViewportData(60, 110);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [160]);

      // viewport 65->115
      viewportData = linesLayout.getLinesViewportData(65, 115);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [160]);

      // viewport 50->159
      viewportData = linesLayout.getLinesViewportData(50, 159);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 6);
      expect(viewportData.relativeVerticalOffset, [50]);

      // viewport 50->160
      viewportData = linesLayout.getLinesViewportData(50, 160);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 6);
      expect(viewportData.relativeVerticalOffset, [50]);

      // viewport 51->161
      viewportData = linesLayout.getLinesViewportData(51, 161);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [50, 160]);

      // viewport 150->169
      viewportData = linesLayout.getLinesViewportData(150, 169);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [160]);

      // viewport 159->169
      viewportData = linesLayout.getLinesViewportData(159, 169);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [160]);

      // viewport 160->169
      viewportData = linesLayout.getLinesViewportData(160, 169);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [160]);

      // viewport 160->1000
      viewportData = linesLayout.getLinesViewportData(160, 1000);
      expect(viewportData.startLineNumber, 7);
      expect(viewportData.endLineNumber, 10);
      expect(viewportData.completelyVisibleStartLineNumber, 7);
      expect(viewportData.completelyVisibleEndLineNumber, 10);
      expect(viewportData.relativeVerticalOffset, [160, 170, 180, 190]);
    });

    test('LinesLayout getLinesViewportData 2 & getWhitespaceViewportData', () {
      final linesLayout = createLayout(10, 10);
      final a = insertWhitespace(linesLayout, 6, 0, 100, 0);
      final b = insertWhitespace(linesLayout, 7, 0, 50, 0);

      // 10 lines
      // whitespace: - a(6,100), b(7, 50)
      expect(linesLayout.linesTotalHeight, 250);
      expect(linesLayout.getVerticalOffsetForLineNumber(1), 0);
      expect(linesLayout.getVerticalOffsetForLineNumber(2), 10);
      expect(linesLayout.getVerticalOffsetForLineNumber(3), 20);
      expect(linesLayout.getVerticalOffsetForLineNumber(4), 30);
      expect(linesLayout.getVerticalOffsetForLineNumber(5), 40);
      expect(linesLayout.getVerticalOffsetForLineNumber(6), 50);
      expect(linesLayout.getVerticalOffsetForLineNumber(7), 160);
      expect(linesLayout.getVerticalOffsetForLineNumber(8), 220);
      expect(linesLayout.getVerticalOffsetForLineNumber(9), 230);
      expect(linesLayout.getVerticalOffsetForLineNumber(10), 240);

      // viewport 50->160
      var viewportData = linesLayout.getLinesViewportData(50, 160);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 6);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 6);
      expect(viewportData.relativeVerticalOffset, [50]);
      var whitespaceData = linesLayout.getWhitespaceViewportData(50, 160);
      expect(whitespaceData, [
        (id: a, afterLineNumber: 6, verticalOffset: 60, height: 100),
      ]);

      // viewport 50->219
      viewportData = linesLayout.getLinesViewportData(50, 219);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [50, 160]);
      whitespaceData = linesLayout.getWhitespaceViewportData(50, 219);
      expect(whitespaceData, [
        (id: a, afterLineNumber: 6, verticalOffset: 60, height: 100),
        (id: b, afterLineNumber: 7, verticalOffset: 170, height: 50),
      ]);

      // viewport 50->220
      viewportData = linesLayout.getLinesViewportData(50, 220);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 7);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 7);
      expect(viewportData.relativeVerticalOffset, [50, 160]);

      // viewport 50->250
      viewportData = linesLayout.getLinesViewportData(50, 250);
      expect(viewportData.startLineNumber, 6);
      expect(viewportData.endLineNumber, 10);
      expect(viewportData.completelyVisibleStartLineNumber, 6);
      expect(viewportData.completelyVisibleEndLineNumber, 10);
      expect(viewportData.relativeVerticalOffset, [50, 160, 220, 230, 240]);
    });

    test('LinesLayout getWhitespaceAtVerticalOffset', () {
      final linesLayout = createLayout(10, 10);
      final a = insertWhitespace(linesLayout, 6, 0, 100, 0);
      final b = insertWhitespace(linesLayout, 7, 0, 50, 0);

      var whitespace = linesLayout.getWhitespaceAtVerticalOffset(0);
      expect(whitespace, null);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(59);
      expect(whitespace, null);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(60);
      expect(whitespace!.id, a);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(61);
      expect(whitespace!.id, a);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(159);
      expect(whitespace!.id, a);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(160);
      expect(whitespace, null);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(161);
      expect(whitespace, null);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(169);
      expect(whitespace, null);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(170);
      expect(whitespace!.id, b);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(171);
      expect(whitespace!.id, b);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(219);
      expect(whitespace!.id, b);

      whitespace = linesLayout.getWhitespaceAtVerticalOffset(220);
      expect(whitespace, null);
    });

    test('LinesLayout', () {
      final linesLayout = createLayout(100, 20);

      // Insert a whitespace after line number 2, of height 10
      final a = insertWhitespace(linesLayout, 2, 0, 10, 0);
      // whitespaces: a(2, 10)
      expect(linesLayout.whitespacesCount, 1);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(0).height, 10);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
      expect(linesLayout.whitespacesTotalHeight, 10);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 10);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 10);

      // Insert a whitespace again after line number 2, of height 20
      var b = insertWhitespace(linesLayout, 2, 0, 20, 0);
      // whitespaces: a(2, 10), b(2, 20)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(0).height, 10);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 30);
      expect(linesLayout.whitespacesTotalHeight, 30);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 30);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);

      // Change last inserted whitespace height to 30
      changeOneWhitespace(linesLayout, b, 2, 30);
      // whitespaces: a(2, 10), b(2, 30)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(0).height, 10);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 30);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 40);
      expect(linesLayout.whitespacesTotalHeight, 40);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 40);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 40);

      // Remove last inserted whitespace
      removeWhitespace(linesLayout, b);
      // whitespaces: a(2, 10)
      expect(linesLayout.whitespacesCount, 1);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(0).height, 10);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
      expect(linesLayout.whitespacesTotalHeight, 10);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 10);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 10);

      // Add a whitespace before the first line of height 50
      b = insertWhitespace(linesLayout, 0, 0, 50, 0);
      // whitespaces: b(0, 50), a(2, 10)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(0).height, 50);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 10);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
      expect(linesLayout.whitespacesTotalHeight, 60);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 60);

      // Add a whitespace after line 4 of height 20
      insertWhitespace(linesLayout, 4, 0, 20, 0);
      // whitespaces: b(0, 50), a(2, 10), c(4, 20)
      expect(linesLayout.whitespacesCount, 3);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(0).height, 50);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 10);
      expect(linesLayout.getWhitespace(2).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(2).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
      expect(linesLayout.getWhitespacesAccumulatedHeight(2), 80);
      expect(linesLayout.whitespacesTotalHeight, 80);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 60);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 80);

      // Add a whitespace after line 3 of height 30
      insertWhitespace(linesLayout, 3, 0, 30, 0);
      // whitespaces: b(0, 50), a(2, 10), d(3, 30), c(4, 20)
      expect(linesLayout.whitespacesCount, 4);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(0).height, 50);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 10);
      expect(linesLayout.getWhitespace(2).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).height, 30);
      expect(linesLayout.getWhitespace(3).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(3).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
      expect(linesLayout.getWhitespacesAccumulatedHeight(2), 90);
      expect(linesLayout.getWhitespacesAccumulatedHeight(3), 110);
      expect(linesLayout.whitespacesTotalHeight, 110);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 90);
      expect(
        linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5),
        110,
      );

      // Change whitespace after line 2 to height of 100
      changeOneWhitespace(linesLayout, a, 2, 100);
      // whitespaces: b(0, 50), a(2, 100), d(3, 30), c(4, 20)
      expect(linesLayout.whitespacesCount, 4);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(0).height, 50);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).height, 100);
      expect(linesLayout.getWhitespace(2).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).height, 30);
      expect(linesLayout.getWhitespace(3).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(3).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 150);
      expect(linesLayout.getWhitespacesAccumulatedHeight(2), 180);
      expect(linesLayout.getWhitespacesAccumulatedHeight(3), 200);
      expect(linesLayout.whitespacesTotalHeight, 200);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
      expect(
        linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3),
        150,
      );
      expect(
        linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4),
        180,
      );
      expect(
        linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5),
        200,
      );

      // Remove whitespace after line 2
      removeWhitespace(linesLayout, a);
      // whitespaces: b(0, 50), d(3, 30), c(4, 20)
      expect(linesLayout.whitespacesCount, 3);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(0).height, 50);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).height, 30);
      expect(linesLayout.getWhitespace(2).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(2).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 80);
      expect(linesLayout.getWhitespacesAccumulatedHeight(2), 100);
      expect(linesLayout.whitespacesTotalHeight, 100);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 80);
      expect(
        linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5),
        100,
      );

      // Remove whitespace before line 1
      removeWhitespace(linesLayout, b);
      // whitespaces: d(3, 30), c(4, 20)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(0).height, 30);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(1).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
      expect(linesLayout.whitespacesTotalHeight, 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);

      // Delete line 1
      linesLayout.onLinesDeleted(1, 1);
      // whitespaces: d(2, 30), c(3, 20)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(0).height, 30);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
      expect(linesLayout.whitespacesTotalHeight, 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 30);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);

      // Insert a line before line 1
      linesLayout.onLinesInserted(1, 1);
      // whitespaces: d(3, 30), c(4, 20)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(0).height, 30);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 4);
      expect(linesLayout.getWhitespace(1).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
      expect(linesLayout.whitespacesTotalHeight, 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);

      // Delete line 4
      linesLayout.onLinesDeleted(4, 4);
      // whitespaces: d(3, 30), c(3, 20)
      expect(linesLayout.whitespacesCount, 2);
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(0).height, 30);
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).height, 20);
      expect(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
      expect(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
      expect(linesLayout.whitespacesTotalHeight, 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 50);
      expect(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);
    });

    test('LinesLayout findInsertionIndex', () {
      List<EditorWhitespace> makeInternalWhitespace(
        List<int> afterLineNumbers, [
        int ordinal = 0,
      ]) => [
        for (final line in afterLineNumbers)
          EditorWhitespace(const WhitespaceId(0), line, ordinal, 0, 0),
      ];

      List<EditorWhitespace> arr;

      arr = makeInternalWhitespace([]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        0,
      );

      arr = makeInternalWhitespace([1]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );

      arr = makeInternalWhitespace([1, 3]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );

      arr = makeInternalWhitespace([1, 3, 5]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );

      arr = makeInternalWhitespace([1, 3, 5], 3);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );

      arr = makeInternalWhitespace([1, 3, 5, 7]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 7, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 8, ordinal: 0),
        4,
      );

      arr = makeInternalWhitespace([1, 3, 5, 7, 9]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 7, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 8, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 9, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 10, ordinal: 0),
        5,
      );

      arr = makeInternalWhitespace([1, 3, 5, 7, 9, 11]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 7, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 8, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 9, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 10, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 11, ordinal: 0),
        6,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 12, ordinal: 0),
        6,
      );

      arr = makeInternalWhitespace([1, 3, 5, 7, 9, 11, 13]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 7, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 8, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 9, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 10, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 11, ordinal: 0),
        6,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 12, ordinal: 0),
        6,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 13, ordinal: 0),
        7,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 14, ordinal: 0),
        7,
      );

      arr = makeInternalWhitespace([1, 3, 5, 7, 9, 11, 13, 15]);
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 0, ordinal: 0),
        0,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 1, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 2, ordinal: 0),
        1,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 3, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 4, ordinal: 0),
        2,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 5, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 6, ordinal: 0),
        3,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 7, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 8, ordinal: 0),
        4,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 9, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 10, ordinal: 0),
        5,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 11, ordinal: 0),
        6,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 12, ordinal: 0),
        6,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 13, ordinal: 0),
        7,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 14, ordinal: 0),
        7,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 15, ordinal: 0),
        8,
      );
      expect(
        LinesLayout.findInsertionIndex(arr, afterLineNumber: 16, ordinal: 0),
        8,
      );
    });

    test('LinesLayout changeWhitespaceAfterLineNumber & getFirstWhitespaceIndexAfterLineNumber', () {
      final linesLayout = createLayout(100, 20);

      final a = insertWhitespace(linesLayout, 0, 0, 1, 0);
      final b = insertWhitespace(linesLayout, 7, 0, 1, 0);
      final c = insertWhitespace(linesLayout, 3, 0, 1, 0);

      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(0).afterLineNumber, 0);
      expect(linesLayout.getWhitespace(1).id, c); // 3
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).id, b); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --

      // Do not really move a
      changeOneWhitespace(linesLayout, a, 1, 1);

      expect(linesLayout.getWhitespace(0).id, a); // 1
      expect(linesLayout.getWhitespace(0).afterLineNumber, 1);
      expect(linesLayout.getWhitespace(1).id, c); // 3
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).id, b); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --

      // Do not really move a
      changeOneWhitespace(linesLayout, a, 2, 1);

      expect(linesLayout.getWhitespace(0).id, a); // 2
      expect(linesLayout.getWhitespace(0).afterLineNumber, 2);
      expect(linesLayout.getWhitespace(1).id, c); // 3
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).id, b); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --

      // Change a to conflict with c => a gets placed after c
      changeOneWhitespace(linesLayout, a, 3, 1);

      expect(linesLayout.getWhitespace(0).id, c); // 3
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).id, a); // 3
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).id, b); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --

      // Make a no-op
      changeOneWhitespace(linesLayout, c, 3, 1);

      expect(linesLayout.getWhitespace(0).id, c); // 3
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).id, a); // 3
      expect(linesLayout.getWhitespace(1).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(2).id, b); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0); // c
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --

      // Conflict c with b => c gets placed after b
      changeOneWhitespace(linesLayout, c, 7, 1);

      expect(linesLayout.getWhitespace(0).id, a); // 3
      expect(linesLayout.getWhitespace(0).afterLineNumber, 3);
      expect(linesLayout.getWhitespace(1).id, b); // 7
      expect(linesLayout.getWhitespace(1).afterLineNumber, 7);
      expect(linesLayout.getWhitespace(2).id, c); // 7
      expect(linesLayout.getWhitespace(2).afterLineNumber, 7);

      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0); // a
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 1); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 1); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 1); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 1); // b
      expect(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1); // --
    });

    test('LinesLayout Bug', () {
      final linesLayout = createLayout(100, 20);

      final a = insertWhitespace(linesLayout, 0, 0, 1, 0);
      final b = insertWhitespace(linesLayout, 7, 0, 1, 0);

      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, b); // 7

      final c = insertWhitespace(linesLayout, 3, 0, 1, 0);

      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, c); // 3
      expect(linesLayout.getWhitespace(2).id, b); // 7

      final d = insertWhitespace(linesLayout, 2, 0, 1, 0);
      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, d); // 2
      expect(linesLayout.getWhitespace(2).id, c); // 3
      expect(linesLayout.getWhitespace(3).id, b); // 7

      final e = insertWhitespace(linesLayout, 8, 0, 1, 0);
      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, d); // 2
      expect(linesLayout.getWhitespace(2).id, c); // 3
      expect(linesLayout.getWhitespace(3).id, b); // 7
      expect(linesLayout.getWhitespace(4).id, e); // 8

      final f = insertWhitespace(linesLayout, 11, 0, 1, 0);
      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, d); // 2
      expect(linesLayout.getWhitespace(2).id, c); // 3
      expect(linesLayout.getWhitespace(3).id, b); // 7
      expect(linesLayout.getWhitespace(4).id, e); // 8
      expect(linesLayout.getWhitespace(5).id, f); // 11

      final g = insertWhitespace(linesLayout, 10, 0, 1, 0);
      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, d); // 2
      expect(linesLayout.getWhitespace(2).id, c); // 3
      expect(linesLayout.getWhitespace(3).id, b); // 7
      expect(linesLayout.getWhitespace(4).id, e); // 8
      expect(linesLayout.getWhitespace(5).id, g); // 10
      expect(linesLayout.getWhitespace(6).id, f); // 11

      final h = insertWhitespace(linesLayout, 0, 0, 1, 0);
      expect(linesLayout.getWhitespace(0).id, a); // 0
      expect(linesLayout.getWhitespace(1).id, h); // 0
      expect(linesLayout.getWhitespace(2).id, d); // 2
      expect(linesLayout.getWhitespace(3).id, c); // 3
      expect(linesLayout.getWhitespace(4).id, b); // 7
      expect(linesLayout.getWhitespace(5).id, e); // 8
      expect(linesLayout.getWhitespace(6).id, g); // 10
      expect(linesLayout.getWhitespace(7).id, f); // 11
    });
  });

  // Not from upstream
  group('LinesLayout', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('far down the places are counted from a multiple of 500000', () {
      final layout = createLayout(100000, 20);
      for (final (top, delta) in [
        (499980, 0),
        (500000, 500000),
        (999980, 500000),
        (1000000, 1000000),
      ]) {
        final view = layout.getLinesViewportData(top, top + 40);
        expect(view.bigNumbersDelta, delta);
        expect(view.relativeVerticalOffset.first, top - delta);
      }
    });

    test('lines without a height are all at the top', () {
      final view = createLayout(3, 0).getLinesViewportData(0, 40);
      expect(view.bigNumbersDelta, 0);
      expect(view.relativeVerticalOffset, everyElement(0));
    });

    test('without padding nothing is in it', () {
      final layout = createLayout(10, 20);
      expect(layout.isInTopPadding(-1), isFalse);
      expect(layout.isInBottomPadding(200), isFalse);
    });

    test('changes of the spaces are kept when the callback throws', () {
      final layout = createLayout(10, 20);
      expect(
        () => layout.changeWhitespace((accessor) {
          accessor.insertWhitespace(2, ordinal: 0, height: 5, minWidth: 0);
          throw StateError('stop');
        }),
        throwsStateError,
      );
      expect(layout.linesTotalHeight, 205);
    });

    test('spaces that come together by a deletion are in their order', () {
      final layout = createLayout(10, 20);
      final names = {
        insertWhitespace(layout, 1, 5, 1, 0): 'z',
        insertWhitespace(layout, 2, 3, 2, 0): 'a',
        insertWhitespace(layout, 3, 1, 4, 0): 'b',
        insertWhitespace(layout, 3, 3, 8, 0): 'c',
        insertWhitespace(layout, 6, 0, 16, 0): 'd',
      };
      String order() => [
        for (final it in layout.whitespaces)
          '${names[it.id]}${it.afterLineNumber}',
      ].join(' ');

      expect(layout.whitespacesTotalHeight, 31);
      layout.onLinesDeleted(2, 3);
      expect(order(), 'b1 a1 c1 z1 d4');
      expect(
        [for (var i = 0; i < 5; i++) layout.getWhitespacesAccumulatedHeight(i)],
        [4, 6, 14, 15, 31],
      );
      names[insertWhitespace(layout, 1, 3, 1, 0)] = 'n';
      expect(order(), 'b1 a1 c1 n1 z1 d4');
      layout.onLinesDeleted(1, 1);
      expect(order(), 'b0 a0 c0 n0 z0 d3');
    });

    test('finds spaces by their number and by the line in front', () {
      final layout = createLayout(10, 20);
      final a = insertWhitespace(layout, 2, 0, 5, 0);
      final b = insertWhitespace(layout, 4, 0, 6, 0);
      final c = insertWhitespace(layout, 5, 0, 7, 0);
      List<WhitespaceId> behind(int line, int count) => [
        for (final it in layout.getWhitespacesBehind(line, count)) it.id,
      ];

      expect(layout.getWhitespaceById(b)?.height, 6);
      expect(
        [behind(2, 1), behind(2, 3), behind(3, 1), behind(4, 9)],
        [
          [a],
          [a, b],
          isEmpty,
          [b, c],
        ],
      );
      removeWhitespace(layout, b);
      expect(layout.getWhitespaceById(b), null);
      layout.changeWhitespace((accessor) {
        accessor
          ..removeWhitespace(a)
          ..changeOneWhitespace(c, afterLineNumber: 1, height: 3);
      });
      expect(layout.getWhitespaceById(a), null);
      expect(layout.getWhitespaceById(c)?.afterLineNumber, 1);
    });

    test('a space can get another order and another least width', () {
      // One change is made in place, several are sorted together.
      for (final others in [0, 1]) {
        final layout = createLayout(10, 20);
        final a = insertWhitespace(layout, 2, 1, 5, 30);
        final b = insertWhitespace(layout, 2, 2, 6, 10);
        final c = insertWhitespace(layout, 7, 0, 7, 0);
        void change(WhitespaceId id, {int? ordinal, int? minWidth}) =>
            layout.changeWhitespace((accessor) {
              accessor.changeOneWhitespace(
                id,
                afterLineNumber: 2,
                height: 5,
                ordinal: ordinal,
                minWidth: minWidth,
              );
              for (var i = 0; i < others; i++) {
                accessor.changeOneWhitespace(c, afterLineNumber: 7, height: 7);
              }
            });
        String order() => [
          for (final it in layout.whitespaces)
            if (it.id == a) 'a' else if (it.id == b) 'b' else 'c',
        ].join();

        expect((order(), layout.whitespaceMinWidth), ('abc', 30));
        change(a, ordinal: 3);
        expect((order(), layout.whitespaceMinWidth), ('bac', 30));
        expect(layout.getWhitespaceAtVerticalOffset(41)?.id, b);
        expect(layout.getWhitespaceAtVerticalOffset(46)?.id, a);
        change(a, minWidth: 8);
        expect((order(), layout.whitespaceMinWidth), ('bac', 10));
        change(b, minWidth: 40);
        expect((order(), layout.whitespaceMinWidth), ('bac', 40));
        change(b);
        expect((order(), layout.whitespaceMinWidth), ('bac', 40));
      }
    });

    test('the lines of a viewport are kept until something changes', () {
      List<Object> describe(PartialViewLinesViewportData data) => [
        data.bigNumbersDelta,
        data.startLineNumber,
        data.endLineNumber,
        data.relativeVerticalOffset,
        data.centeredLineNumber,
        data.completelyVisibleStartLineNumber,
        data.completelyVisibleEndLineNumber,
        data.lineHeight,
      ];

      final layout = createLayout(20, 10);
      void expectNew(void Function() change) {
        final before = layout.getLinesViewportData(35, 95);
        expect(layout.getLinesViewportData(35, 95), same(before));
        change();
        final after = describe(layout.getLinesViewportData(35, 95));
        expect(after, isNot(describe(before)));
        // Another place in between makes it anew.
        layout.getLinesViewportData(0, 1);
        expect(describe(layout.getLinesViewportData(35, 95)), after);
      }

      expect(layout.getLinesViewportData(35, 95).endLineNumber, 10);
      expect(layout.getLinesViewportData(35, 75).endLineNumber, 8);
      expect(layout.getLinesViewportData(55, 75).startLineNumber, 6);

      late WhitespaceId id;
      expectNew(() => id = insertWhitespace(layout, 4, 0, 3, 0));
      expectNew(
        () => layout.changeWhitespace(
          (accessor) =>
              accessor.changeOneWhitespace(id, afterLineNumber: 5, height: 4),
        ),
      );
      expectNew(() => layout.onLinesInserted(2, 3));
      expectNew(() => layout.onLinesDeleted(2, 2));
      expectNew(() => layout.setPadding(top: 7, bottom: 0));
      expectNew(
        () => layout.changeLineHeights((accessor) {
          void setHeight(String id, int line) =>
              accessor.insertOrChangeCustomLineHeight(
                id,
                startLineNumber: line,
                endLineNumber: line,
                lineHeight: 17,
              );
          setHeight('a', 3);
          // Also between two changes
          final first = describe(layout.getLinesViewportData(35, 95));
          setHeight('b', 4);
          final second = describe(layout.getLinesViewportData(35, 95));
          expect(second, isNot(first));
          accessor.removeCustomLineHeight('b');
          expect(describe(layout.getLinesViewportData(35, 95)), first);
        }),
      );
      expectNew(() => layout.defaultLineHeight = 12);
      expectNew(
        () => layout.changeWhitespace(
          (accessor) => accessor.removeWhitespace(id),
        ),
      );
      expectNew(() => layout.onFlushed(6, const []));
    });

    test('the lines of a viewport have their own heights', () {
      final layout = createLayout(12, 10)
        ..changeLineHeights((accessor) {
          for (final (id, from, to, height) in [
            ('a', 2, 3, 15.0),
            ('b', 4, 4, 25.0),
            ('c', 8, 8, 5.0),
          ]) {
            accessor.insertOrChangeCustomLineHeight(
              id,
              startLineNumber: from,
              endLineNumber: to,
              lineHeight: height,
            );
          }
        });
      expect(layout.getLinesViewportData(0, 1000).relativeVerticalOffset, [
        for (var line = 1; line <= 12; line++)
          layout.getVerticalOffsetForLineNumber(line),
      ]);
      expect(layout.getLinesViewportData(0, 1000).relativeVerticalOffset, [
        ...[0, 10, 25, 40, 65, 75, 85, 95, 100, 110, 120, 130],
      ]);
      for (var first = 1; first <= 12; first++) {
        final top = layout.getVerticalOffsetForLineNumber(first);
        expect(layout.getLinesViewportData(top, 1000).relativeVerticalOffset, [
          for (var line = first; line <= 12; line++)
            layout.getVerticalOffsetForLineNumber(line),
        ]);
      }
      // The last line is only visible as a whole if its own height fits.
      PartialViewLinesViewportData upTo(int bottom) =>
          layout.getLinesViewportData(0, bottom);
      expect(upTo(64).completelyVisibleEndLineNumber, 3);
      expect(upTo(65).completelyVisibleEndLineNumber, 4);
    });

    test('the list of the spaces belongs to the caller', () {
      final layout = createLayout(10, 20);
      insertWhitespace(layout, 2, 0, 5, 0);
      layout.whitespaces.clear();
      expect(layout.whitespaces, hasLength(1));
      expect(layout.whitespacesCount, 1);
    });
  });
}
