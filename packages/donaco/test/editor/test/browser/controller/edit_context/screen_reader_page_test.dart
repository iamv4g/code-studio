// Upstream: src/vs/editor/test/browser/controller/textAreaState.test.ts, the suite
// SimplePagedScreenReaderStrategy. The other tests there are about the textarea,
// which the port does not have.
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/screen_reader_page.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../view_model/test_view_model.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  void check(
    List<String> lines,
    Selection selection,
    String text,
    int anchorOffset,
    int cursorOffset, {
    int linesPerPage = 10,
    int? maximumLength,
  }) => testViewModel(lines, EditorOptions(), (viewModel, _, _) {
    final page = ScreenReaderPage.of(
      viewModel,
      selection,
      linesPerPage: linesPerPage,
      maximumLength: maximumLength,
    );
    expect(page.text, text);
    expect(
      (page.anchorOffset, page.cursorOffset),
      (anchorOffset, cursorOffset),
    );
  });

  group('SimplePagedScreenReaderStrategy', () {
    test('simple', () {
      const text = 'Hello world!';
      check([text], const Selection(1, 13, 1, 13), text, 12, 12);
      check([text], const Selection(1, 1, 1, 1), text, 0, 0);
      check([text], const Selection(1, 1, 1, 6), text, 0, 5);
    });

    test('multiline', () {
      const lines = ['Hello world!', 'How are you?'];
      final text = lines.join('\n');
      check(lines, const Selection(1, 1, 1, 1), text, 0, 0);
      check(lines, const Selection(2, 1, 2, 1), text, 13, 13);
    });

    test('page', () {
      final lines = [for (var i = 1; i <= 21; i++) 'L$i'];
      final first = '${lines.take(10).join('\n')}\n';
      final second = '${lines.skip(10).take(10).join('\n')}\n';
      check(lines, const Selection(1, 1, 1, 1), first, 0, 0);
      check(lines, const Selection(11, 1, 11, 1), second, 0, 0);
      check(lines, const Selection(12, 1, 12, 1), second, 4, 4);
      check(lines, const Selection(21, 1, 21, 1), 'L21', 0, 0);
    });
  });

  // ---- Tests of the port

  final lines = [for (var i = 1; i <= 9; i++) 'L$i'];

  test('a selection backwards has its cursor in front', () {
    check(['Hello'], const Selection(1, 4, 1, 2), 'Hello', 3, 1);
  });

  test('of a selection over many pages there are the first and the last', () {
    const text = 'L3\nL4\n…L7\nL8\n';
    check(lines, const Selection(3, 2, 8, 3), text, 1, 12, linesPerPage: 2);
    check(lines, const Selection(8, 3, 3, 2), text, 12, 1, linesPerPage: 2);
  });

  test('a selection over two pages has both', () {
    check(
      lines,
      const Selection(3, 2, 6, 3),
      'L3\nL4\nL5\nL6\n',
      1,
      11,
      linesPerPage: 2,
    );
  });

  test('a length can be the limit too', () {
    void checkIn(Selection selection, String text, int from, int to) => check(
      ['abcdefghijklmnop'],
      selection,
      text,
      from,
      to,
      maximumLength: 3,
    );
    checkIn(const Selection(1, 9, 1, 9), 'fghijk', 3, 3);
    checkIn(const Selection(1, 4, 1, 14), 'abcdef…klmnop', 3, 10);
    // As long as both ends together, so that nothing is left out.
    checkIn(const Selection(1, 6, 1, 12), 'cdefghijklmn', 3, 9);
    checkIn(const Selection(1, 6, 1, 13), 'cdefgh…jklmno', 3, 10);
    // Not longer than the limit.
    checkIn(const Selection(1, 4, 1, 4), 'abcdef', 3, 3);
    checkIn(const Selection(1, 14, 1, 14), 'klmnop', 3, 3);
  });

  test('what is left out can grow in steps', () {
    testViewModel(['abcdefghijklmnop'], EditorOptions(), (viewModel, _, _) {
      ScreenReaderPage of(int from, int to) => .of(
        viewModel,
        Selection(1, from + 1, 1, to + 1),
        linesPerPage: 10,
        maximumLength: 5,
        lengthStep: 3,
      );
      for (final (cursor, text) in [
        (0, 'abcd'),
        (5, 'abcdefghij'),
        (6, 'defghij'),
        (7, 'defghij'),
        (8, 'defghijklm'),
        (9, 'ghijklm'),
        (10, 'ghijklm'),
        (11, 'ghijklmnop'),
        (16, 'mnop'),
      ]) {
        final page = of(cursor, cursor);
        expect(page.text, text, reason: '$cursor');
        expect(
          page.selectionBetween(page.anchorOffset, page.cursorOffset),
          Selection(1, cursor + 1, 1, cursor + 1),
        );
        expect(page.gapOffset, isNull);
      }
      // The ends of a selection have no steps.
      final page = of(2, 14);
      expect(page.text, 'abcdefg…jklmnop');
      expect(page.gapOffset, 7);
    });
  });

  test('a length is the limit for each end over many pages', () {
    check(
      ['abcdefgh', '', '', 'ijklmnop'],
      const Selection(1, 5, 4, 5),
      'cdef…klmn',
      2,
      7,
      linesPerPage: 1,
      maximumLength: 2,
    );
  });

  test('a character of two halves is not cut', () {
    check(['a😀b'], const Selection(1, 5, 1, 5), '😀b', 3, 3, maximumLength: 2);
  });

  test('a limit holds with folded lines too', () {
    testViewModel(
      ['x', for (var i = 0; i < 100; i++) 'h' * 9, 'y'],
      EditorOptions(),
      (viewModel, _, _) {
        viewModel.setHiddenAreas([const Range(2, 1, 101, 1)]);
        ScreenReaderPage of(Selection selection) =>
            .of(viewModel, selection, linesPerPage: 100, maximumLength: 5);
        expect(viewModel.lineCount, 2);
        final page = of(const Selection(1, 1, 2, 2));
        expect(page.text, 'x\nhhh…hhh\ny');
        // The place between the letters is within what is folded.
        expect(page.selectionBetween(4, 8), const Selection(2, 3, 101, 9));
        expect(of(const Selection(1, 1, 1, 1)).text, 'x\nhhh');
        expect(of(const Selection(2, 1, 2, 1)).text, 'hhhh\ny');
      },
    );
  });

  test('a page begins at a wrap, and behind folded lines', () {
    testViewModel(
      ['abcdef', 'one', 'two', 'end'],
      EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 3),
      (viewModel, _, _) {
        ScreenReaderPage of(int lineNumber) => .of(
          viewModel,
          Selection(lineNumber, 2, lineNumber, 2),
          linesPerPage: 1,
        );
        final wrapped = of(2);
        expect(wrapped.text, 'def\n');
        expect(wrapped.selectionBetween(1, 4), const Selection(1, 5, 2, 1));
        viewModel.setHiddenAreas([const Range(2, 1, 3, 1)]);
        final behind = of(3);
        expect(behind.text, 'end');
        expect(behind.selectionBetween(0, 2), const Selection(4, 1, 4, 3));
      },
    );
  });

  test('the ends of a selection over many pages are cut with folded lines', () {
    testViewModel(
      ['ab', 'cd', 'folded', 'ef', 'gh', 'ijklmn', 'op'],
      EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 3),
      (viewModel, _, _) {
        viewModel.setHiddenAreas([const Range(3, 1, 3, 1)]);
        const selection = Selection(1, 2, 6, 2);
        ScreenReaderPage of(int? maximumLength) => .of(
          viewModel,
          selection,
          linesPerPage: 2,
          maximumLength: maximumLength,
        );
        final whole = of(null);
        expect(whole.text, 'ab\ncd\nfolded\n…ijklmn\n');
        expect(whole.selectionBetween(14, 15), const Selection(6, 1, 6, 2));
        final limited = of(5);
        expect(limited.text, 'ab\ncd\n…ijklmn\n');
        expect(limited.selectionBetween(7, 8), const Selection(6, 1, 6, 2));
      },
    );
  });

  test('a cut page gives its selection back', () {
    const parts = ['a', 'bcd', '😀', '\n', '\n'];
    final random = Random(1);
    for (var i = 0; i < 2000; i++) {
      String text() => [
        for (var i = random.nextInt(30); i > 0; i--)
          parts[random.nextInt(parts.length)],
      ].join();
      testViewModel(
        text().split('\n'),
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 4),
        (viewModel, model, _) {
          if (random.nextBool()) {
            model.pushEol(.crlf);
          }
          if (random.nextBool() && model.lineCount > 3) {
            viewModel.setHiddenAreas([const Range(2, 1, 3, 1)]);
          }
          final converter = viewModel.coordinatesConverter;
          Position somewhere() => converter.convertModelPositionToViewPosition(
            model.validatePosition(
              model.getPositionAt(random.nextInt(model.getValueLength() + 1)),
            ),
          );
          final from = somewhere(), to = somewhere();
          final page = ScreenReaderPage.of(
            viewModel,
            .fromPositions(from, to),
            linesPerPage: 1 + random.nextInt(6),
            maximumLength: 1 + random.nextInt(6),
          );
          final expected = Selection.fromPositions(
            converter.convertViewPositionToModelPosition(from),
            converter.convertViewPositionToModelPosition(to),
          );
          final ScreenReaderPage(:text, :anchorOffset, :cursorOffset) = page;
          expect(
            page.selectionBetween(anchorOffset, cursorOffset),
            expected,
            reason: '$i: "$text"',
          );
          for (var offset = 0; offset <= text.length; offset++) {
            final place = page.selectionBetween(offset, offset).position;
            expect(
              place.column,
              lessThanOrEqualTo(model.getLineMaxColumn(place.lineNumber)),
              reason: '$i: $offset in "$text"',
            );
          }
        },
      );
    }
  });

  test('CRLF counts as one character in it', () {
    testViewModel(lines, EditorOptions(), (viewModel, model, _) {
      model.pushEol(.crlf);
      const selection = Selection(3, 2, 8, 3);
      final page = ScreenReaderPage.of(viewModel, selection, linesPerPage: 2);
      expect(page.text, 'L3\nL4\n…L7\nL8\n');
      expect((page.anchorOffset, page.cursorOffset), (1, 12));
      expect(page.selectionBetween(1, 12), selection);
      final both = ScreenReaderPage.of(viewModel, selection, linesPerPage: 9);
      expect(both.text, lines.join('\n'));
      expect((both.anchorOffset, both.cursorOffset), (7, 23));
    });
  });

  test('nothing is cut of what is as long as the limit, also with CRLF', () {
    // Both characters of the line end count.
    testViewModel(['ab', 'cd'], EditorOptions(), (viewModel, model, _) {
      model.pushEol(.crlf);
      ScreenReaderPage page(Position position, int maximumLength) => .of(
        viewModel,
        .fromPositions(position),
        linesPerPage: 10,
        maximumLength: maximumLength,
      );
      const start = Position(1, 1), end = Position(2, 3);
      expect(page(end, 6).text, 'ab\ncd');
      expect(page(start, 6).text, 'ab\ncd');
      expect(page(end, 5).text, hasLength(lessThan(5)));
      expect(page(start, 5).text, hasLength(lessThan(5)));
    });
  });

  group('without a size it is the lines of the selection', () {
    ScreenReaderPage pageOfCursor(List<String> lines, Selection selection) {
      late ScreenReaderPage page;
      testViewModel(lines, EditorOptions(), (viewModel, _, _) {
        viewModel.setSelections('test', [selection]);
        page = .ofCursor(viewModel, linesPerPage: null);
      });
      return page;
    }

    void checkCursor(
      List<String> lines,
      Selection selection,
      String text,
      int anchorOffset,
      int cursorOffset,
    ) => testViewModel(lines, EditorOptions(), (viewModel, _, _) {
      viewModel.setSelections('test', [selection]);
      final page = ScreenReaderPage.ofCursor(viewModel, linesPerPage: null);
      expect(page.text, text);
      expect(
        (page.anchorOffset, page.cursorOffset),
        (anchorOffset, cursorOffset),
      );
      expect(page.selectionBetween(anchorOffset, cursorOffset), selection);
    });

    test('without a line break behind them', () {
      const lines = ['one', 'two', 'three', 'four'];
      checkCursor(lines, const Selection(2, 2, 2, 2), 'two', 1, 1);
      checkCursor(lines, const Selection(3, 6, 2, 1), 'two\nthree', 9, 0);
      checkCursor(lines, const Selection(4, 5, 4, 5), 'four', 4, 4);
      checkCursor(lines, const Selection(1, 1, 4, 1), lines.join('\n'), 0, 14);
      checkCursor(const [''], const Selection(1, 1, 1, 1), '', 0, 0);
    });

    test('and both ends of a long one', () {
      final line = 'x' * 999;
      final lines = List.filled(100, line);
      final page = pageOfCursor(lines, const Selection(2, 1, 99, 1000));
      expect(page.text.length, 50001);
      expect(page.gapOffset, 25000);
      expect(
        page.selectionBetween(0, page.text.length),
        const Selection(2, 1, 99, 1000),
      );
    });

    test('and what is near in a long line', () {
      final page = pageOfCursor([
        'x' * 100000,
      ], const Selection(1, 50001, 1, 50001));
      expect(page.text.length, 50000);
      expect(page.cursorOffset, 25000);
    });
  });

  group('back to the text', () {
    test('in a wrapped line, and behind folded ones', () {
      testViewModel(
        ['abcdef', 'one', 'two', 'three'],
        EditorOptions(wordWrap: .wordWrapColumn, wordWrapColumn: 3),
        (viewModel, _, _) {
          viewModel.setHiddenAreas([const Range(2, 1, 3, 1)]);
          final page = ScreenReaderPage.of(
            viewModel,
            const Selection(1, 1, 1, 1),
            linesPerPage: 500,
          );
          expect(page.text, 'abcdef\none\ntwo\nthree');
          expect(page.selectionBetween(5, 17), const Selection(1, 6, 4, 3));
          expect(page.selectionBetween(17, 5), const Selection(4, 3, 1, 6));
        },
      );
    });

    test('of a page in the middle, with other line ends', () {
      testViewModel(['one', 'two', 'three', 'four'], EditorOptions(), (
        viewModel,
        model,
        _,
      ) {
        model.pushEol(.crlf);
        final page = ScreenReaderPage.of(
          viewModel,
          const Selection(3, 1, 3, 1),
          linesPerPage: 2,
        );
        expect(page.text, 'three\nfour');
        Position at(int offset) =>
            page.selectionBetween(offset, offset).position;
        expect(at(0), const Position(3, 1));
        expect(at(5), const Position(3, 6));
        expect(at(6), const Position(4, 1));
        expect(at(10), const Position(4, 5));
        // A screen reader may have another text by now.
        expect(at(99), const Position(4, 5));
        expect(at(-1), const Position(3, 1));
      });
    });

    test('of a page that begins with an empty line', () {
      testViewModel(['', 'one'], EditorOptions(), (viewModel, _, _) {
        final page = ScreenReaderPage.of(
          viewModel,
          const Selection(1, 1, 1, 1),
          linesPerPage: 500,
        );
        expect(page.selectionBetween(0, 1), const Selection(1, 1, 2, 1));
      });
    });

    test('behind what is left out', () {
      testViewModel(lines, EditorOptions(), (viewModel, _, _) {
        const selection = Selection(3, 2, 8, 3);
        final page = ScreenReaderPage.of(viewModel, selection, linesPerPage: 2);
        expect(page.text, 'L3\nL4\n…L7\nL8\n');
        expect(
          page.selectionBetween(page.anchorOffset, page.cursorOffset),
          selection,
        );
        expect(page.selectionBetween(6, 7), const Selection(5, 1, 7, 1));
      });
    });
  });
}
