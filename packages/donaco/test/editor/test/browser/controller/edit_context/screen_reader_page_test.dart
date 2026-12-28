// Upstream: src/vs/editor/test/browser/controller/textAreaState.test.ts, the suite
// SimplePagedScreenReaderStrategy. The other tests there are about the textarea,
// which the port does not have.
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
          expect(
            page.selectionBetween(5, 17, viewModel.coordinatesConverter),
            const Selection(1, 6, 4, 3),
          );
          expect(
            page.selectionBetween(17, 5, viewModel.coordinatesConverter),
            const Selection(4, 3, 1, 6),
          );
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
        Position at(int offset) => page
            .selectionBetween(offset, offset, viewModel.coordinatesConverter)
            .position;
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
        expect(
          page.selectionBetween(0, 1, viewModel.coordinatesConverter),
          const Selection(1, 1, 2, 1),
        );
      });
    });

    test('behind what is left out', () {
      testViewModel(lines, EditorOptions(), (viewModel, _, _) {
        const selection = Selection(3, 2, 8, 3);
        final page = ScreenReaderPage.of(viewModel, selection, linesPerPage: 2);
        expect(page.text, 'L3\nL4\n…L7\nL8\n');
        final converter = viewModel.coordinatesConverter;
        expect(
          page.selectionBetween(
            page.anchorOffset,
            page.cursorOffset,
            converter,
          ),
          selection,
        );
        expect(
          page.selectionBetween(6, 7, converter),
          const Selection(5, 1, 7, 1),
        );
      });
    });
  });
}
