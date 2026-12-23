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

  // The tests of upstream that guess an indentation. They are part of
  // src/vs/editor/test/common/model/textModel.test.ts, whose other tests need
  // the text model. Upstream asks a model with these texts for its options.
  group('Editor Model - TextModel', () {
    void testGuessIndentation(
      bool defaultInsertSpaces,
      int defaultTabSize,
      bool expectedInsertSpaces,
      int expectedTabSize,
      List<String> text, {
      String? reason,
    }) => expect(
      guess(text, tabSize: defaultTabSize, insertSpaces: defaultInsertSpaces),
      (tabSize: expectedTabSize, insertSpaces: expectedInsertSpaces),
      reason: reason,
    );

    /// With null for what a text does not tell, which leaves the default.
    /// [onlyWithSpaces] is for a tab size that only a text with spaces has.
    void assertGuess(
      bool? expectedInsertSpaces,
      int? expectedTabSize,
      List<String> text, {
      bool onlyWithSpaces = false,
      String? reason,
    }) {
      for (final (defaultInsertSpaces, defaultTabSize) in const [
        (true, 13370),
        (false, 13371),
      ]) {
        final insertSpaces = expectedInsertSpaces ?? defaultInsertSpaces;
        testGuessIndentation(
          defaultInsertSpaces,
          defaultTabSize,
          insertSpaces,
          onlyWithSpaces && !insertSpaces
              ? defaultTabSize
              : expectedTabSize ?? defaultTabSize,
          text,
          reason: reason,
        );
      }
    }

    test('guess indentation 1', () {
      assertGuess(null, null, [
        'x',
        'x',
        'x',
        'x',
        'x',
        'x',
        'x',
      ], reason: 'no clues');

      assertGuess(false, null, [
        '\tx',
        'x',
        'x',
        'x',
        'x',
        'x',
        'x',
      ], reason: 'no spaces, 1xTAB');

      assertGuess(true, 2, [
        '  x',
        'x',
        'x',
        'x',
        'x',
        'x',
        'x',
      ], reason: '1x2');

      assertGuess(false, null, [
        '\tx',
        '\tx',
        '\tx',
        '\tx',
        '\tx',
        '\tx',
        '\tx',
      ], reason: '7xTAB');

      assertGuess(null, 2, onlyWithSpaces: true, [
        '\tx',
        '  x',
        '\tx',
        '  x',
        '\tx',
        '  x',
        '\tx',
        '  x',
      ], reason: '4x2, 4xTAB');
      assertGuess(false, null, [
        '\tx',
        ' x',
        '\tx',
        ' x',
        '\tx',
        ' x',
        '\tx',
        ' x',
      ], reason: '4x1, 4xTAB');
      assertGuess(false, null, [
        '\tx',
        '\tx',
        '  x',
        '\tx',
        '  x',
        '\tx',
        '  x',
        '\tx',
        '  x',
      ], reason: '4x2, 5xTAB');
      assertGuess(false, null, [
        '\tx',
        '\tx',
        'x',
        '\tx',
        'x',
        '\tx',
        'x',
        '\tx',
        '  x',
      ], reason: '1x2, 5xTAB');
      assertGuess(false, null, [
        '\tx',
        '\tx',
        'x',
        '\tx',
        'x',
        '\tx',
        'x',
        '\tx',
        '    x',
      ], reason: '1x4, 5xTAB');
      assertGuess(false, null, [
        '\tx',
        '\tx',
        'x',
        '\tx',
        'x',
        '\tx',
        '  x',
        '\tx',
        '    x',
      ], reason: '1x2, 1x4, 5xTAB');

      assertGuess(null, null, [
        'x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
      ], reason: '7x1 - 1 space is never guessed as an indentation');
      assertGuess(true, null, [
        'x',
        '          x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
      ], reason: '1x10, 6x1');
      assertGuess(null, null, [
        '',
        '  ',
        '    ',
        '      ',
        '        ',
        '          ',
        '            ',
        '              ',
      ], reason: 'whitespace lines don\'t count');
      assertGuess(true, 3, [
        'x',
        '   x',
        '   x',
        '    x',
        'x',
        '   x',
        '   x',
        '    x',
        'x',
        '   x',
        '   x',
        '    x',
      ], reason: '6x3, 3x4');
      assertGuess(true, 5, [
        'x',
        '     x',
        '     x',
        '    x',
        'x',
        '     x',
        '     x',
        '    x',
        'x',
        '     x',
        '     x',
        '    x',
      ], reason: '6x5, 3x4');
      assertGuess(true, 7, [
        'x',
        '       x',
        '       x',
        '     x',
        'x',
        '       x',
        '       x',
        '    x',
        'x',
        '       x',
        '       x',
        '    x',
      ], reason: '6x7, 1x5, 2x4');
      assertGuess(true, 2, [
        'x',
        '  x',
        '  x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
        '  x',
        '  x',
      ], reason: '8x2');

      assertGuess(true, 2, [
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
      ], reason: '8x2');
      assertGuess(true, 2, [
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
      ], reason: '4x2, 4x4');
      assertGuess(true, 2, [
        'x',
        '  x',
        '  x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
      ], reason: '6x2, 3x4');
      assertGuess(true, 2, [
        'x',
        '  x',
        '  x',
        '    x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
        '    x',
      ], reason: '4x2, 4x4');
      assertGuess(true, 2, [
        'x',
        '  x',
        '    x',
        '    x',
        'x',
        '  x',
        '    x',
        '    x',
      ], reason: '2x2, 4x4');
      assertGuess(true, 4, [
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
      ], reason: '8x4');
      assertGuess(true, 2, [
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
      ], reason: '2x2, 4x4, 2x6');
      assertGuess(true, 2, [
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
        '      x',
        '        x',
      ], reason: '1x2, 2x4, 2x6, 1x8');
      assertGuess(true, 4, [
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
      ], reason: '6x4, 2x5, 2x8');
      assertGuess(true, 4, [
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
      ], reason: '3x4, 1x5, 2x8');
      assertGuess(true, 4, [
        'x',
        'x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
        'x',
        'x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
      ], reason: '6x4, 2x5, 4x8');
      assertGuess(true, 3, [
        'x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
        'x',
        '   x',
        '    x',
        '    x',
      ], reason: '5x1, 2x0, 1x3, 2x4');
      assertGuess(false, null, [
        '\t x',
        ' \t x',
        '\tx',
      ], reason: 'mixed whitespace 1');
      assertGuess(false, null, [
        '\tx',
        '\t    x',
      ], reason: 'mixed whitespace 2');
    });

    test('issue #44991: Wrong indentation size auto-detection', () {
      assertGuess(true, 4, [
        'a = 10             # 0 space indent',
        'b = 5              # 0 space indent',
        'if a > 10:         # 0 space indent',
        '    a += 1         # 4 space indent      delta 4 spaces',
        '    if b > 5:      # 4 space indent',
        '        b += 1     # 8 space indent      delta 4 spaces',
        '        b += 1     # 8 space indent',
        '        b += 1     # 8 space indent',
        '# comment line 1   # 0 space indent      delta 8 spaces',
        '# comment line 2   # 0 space indent',
        '# comment line 3   # 0 space indent',
        '        b += 1     # 8 space indent      delta 8 spaces',
        '        b += 1     # 8 space indent',
        '        b += 1     # 8 space indent',
      ]);
    });

    test('issue #55818: Broken indentation detection', () {
      assertGuess(true, 2, [
        '',
        '/* REQUIRE */',
        '',
        'const foo = require ( \'foo\' ),',
        '      bar = require ( \'bar\' );',
        '',
        '/* MY FN */',
        '',
        'function myFn () {',
        '',
        '  const asd = 1,',
        '        dsa = 2;',
        '',
        '  return bar ( foo ( asd ) );',
        '',
        '}',
        '',
        '/* EXPORT */',
        '',
        'module.exports = myFn;',
        '',
      ]);
    });

    test('issue #70832: Broken indentation detection', () {
      assertGuess(false, null, [
        'x',
        'x',
        'x',
        'x',
        '	x',
        '		x',
        '    x',
        '		x',
        '	x',
        '		x',
        '	x',
        '	x',
        '	x',
        '	x',
        'x',
      ]);
    });

    test('issue #62143: Broken indentation detection', () {
      // works before the fix
      assertGuess(true, 2, ['x', 'x', '  x', '  x']);

      // works before the fix
      assertGuess(true, 2, ['x', '  - item2', '  - item3']);

      // works before the fix
      testGuessIndentation(true, 2, true, 2, ['x x', '  x', '  x']);

      // fails before the fix
      // empty space inline breaks the indentation guess
      testGuessIndentation(true, 2, true, 2, ['x x', '  x', '  x', '    x']);

      testGuessIndentation(true, 2, true, 2, [
        '<!--test1.md -->',
        '- item1',
        '  - item2',
        '    - item3',
      ]);
    });

    test('issue #84217: Broken indentation detection', () {
      assertGuess(true, 4, ['def main():', '    print(\'hello\')']);
      assertGuess(true, 4, [
        'def main():',
        '    with open(\'foo\') as fp:',
        '        print(fp.read())',
      ]);
    });

    test('issue #65668: YAML file indented with 2 spaces', () {
      // Full YAML file from the issue - should detect as 2 spaces
      assertGuess(true, 2, [
        'version: 2',
        '',
        'jobs:',
        '  build:',
        '    docker:',
        '      - circleci/golang:1.11',
        '',
        '  environment:',
        '    TEST_RESULTS: /tmp/test-results',
        '',
        '  steps:',
        '    - checkout',
        '    - run: mkdir -p \$TEST_RESULTS',
        '',
        '    - restore_cache:',
        '        keys:',
        '          - v1-pkg-cache',
        '',
        '    - run:',
        '        name: dep ensure',
        '        command: dep ensure -v',
        '',
        '    - run:',
        '        name: Run unit tests',
        '        command: |',
        '          trap "go-junit-report <\${TEST_RESULTS}/go-test.out > \${TEST_RESULTS}/go-test-report.xml" EXIT',
        '          go test -v ./... | tee \${TEST_RESULTS}/go-test.out',
        '',
        '    - run:',
        '        name: Build',
        '        command: go build -v',
        '',
        '    - save_cache:',
        '        key: v1-pkg-cache',
        '        paths:',
        '          - "/go/pkg"',
        '',
        '    - store_artifacts:',
        '        path: /tmp/test-results',
        '        destination: raw-test-output',
        '',
        '    - store_test_results:',
        '        path: /tmp/test-results',
      ]);
    });

    test(
      'issue #249040: 4-space indent should win over 2-space when predominant',
      () {
        // File with mostly 4-space indents but some 2-space indents should detect as 4 spaces
        assertGuess(true, 4, [
          'function foo() {',
          '    let a = 1;',
          '    let b = 2;',
          '    if (true) {',
          '        console.log(a);',
          '        console.log(b);',
          '    }',
          '    const obj = {',
          '      x: 1,', // 2-space indent here
          '      y: 2', // 2-space indent here
          '    };',
          '    return obj;',
          '}',
        ]);
      },
    );
  });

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
