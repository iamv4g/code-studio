import 'package:donaco/src/editor/common/model/indentation_guesser.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

void main() {
  GuessedIndentation guess(
    List<String> lines, {
    int tabSize = 7,
    bool insertSpaces = false,
  }) => guessIndentation(
    (PieceTreeTextBufferBuilder()..acceptChunk(lines.join('\n')))
        .finish()
        .create(.lf),
    defaultTabSize: tabSize,
    defaultInsertSpaces: insertSpaces,
  );

  group('guessIndentation, not in upstream:', () {
    test('takes the default without indented lines', () {
      for (final insertSpaces in [true, false]) {
        expect(guess(['a', '', '  ', ' b'], insertSpaces: insertSpaces), (
          tabSize: 7,
          insertSpaces: insertSpaces,
        ));
      }
    });

    test('guesses the most frequent difference', () {
      for (var size = 2; size <= 8; size++) {
        final indent = ' ' * size;
        expect(guess(['a', '${indent}b', '$indent${indent}c', 'd']), (
          tabSize: size,
          insertSpaces: true,
        ));
      }
      expect(guess(['a', '${' ' * 9}b']), (tabSize: 7, insertSpaces: true));
    });

    test('keeps the tab size when most lines have tabs', () {
      expect(guess(['a', '\tb', '\t\tc', '  d'], insertSpaces: true), (
        tabSize: 7,
        insertSpaces: false,
      ));
    });

    test('prefers 2 when it is nearly as frequent as 4', () {
      List<String> lines(int two, int four) => [
        for (var i = 0; i < two; i++) ...['a', '  b', '  b', 'a'],
        for (var i = 0; i < four; i++) ...['a', '    b', '    b', 'a'],
      ];
      expect(guess(lines(2, 3)).tabSize, 2);
      expect(guess(lines(3, 5)).tabSize, 4);
      expect(guess(lines(0, 5)).tabSize, 4);
    });

    test('does not count what looks like an alignment', () {
      const lines = ['const a = 1,', '      b = 2;'];
      expect(guess(lines), (tabSize: 7, insertSpaces: true));
      expect(guess(lines, tabSize: 6, insertSpaces: true).tabSize, 6);
      expect(guess(['const a = 1;', '      b = 2;']).tabSize, 6);
      expect(guess(['a ,', '  b']), (tabSize: 7, insertSpaces: true));
    });

    test('compares with the line before what looks like an alignment', () {
      // The second line is aligned by one space after the tab. So the third has
      // 3 spaces more than the first, not 2 more than the second.
      final spaces = '${' ' * 9}d';
      expect(
        guess([
          ' \ta,',
          ' \t b',
          ' \t   c',
          for (var i = 0; i < 4; i++) spaces,
        ]),
        (tabSize: 3, insertSpaces: true),
      );
    });

    test('divides spaces by the tabs they stand for', () {
      const eight = '        ';
      expect(guess(['\t\ta', '${eight}b', '${eight}c']), (
        tabSize: 4,
        insertSpaces: true,
      ));
    });

    test('reads only the first 10000 lines', () {
      final lines = [...List.filled(9999, 'a'), '  b', '    c'];
      expect(guess(lines), (tabSize: 2, insertSpaces: true));
      expect(guess([...List.filled(10000, 'a'), '  b']), (
        tabSize: 7,
        insertSpaces: false,
      ));
    });
  });
}
