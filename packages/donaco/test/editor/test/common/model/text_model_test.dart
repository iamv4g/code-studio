// Upstream: src/vs/editor/test/common/model/textModel.test.ts
import 'dart:async';
import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';
import '../test_text_model.dart';

void main() {
  group('TextModelData.fromString', () {
    void testTextModelDataFromString(
      String text, {
      required String eol,
      required List<String> lines,
      required bool containsRtl,
      required bool isBasicAscii,
    }) {
      final buffer = createTextBufferFactory(text)
          .create(kDefaultTextModelCreationOptions.defaultEol);
      expect(buffer.eol, eol);
      expect(buffer.getLinesContent(), lines);
      expect(buffer.mightContainRtl, containsRtl);
      expect(buffer.mightContainNonBasicAscii, !isBasicAscii);
    }

    test('one line text', () {
      testTextModelDataFromString(
        'Hello world!',
        eol: '\n',
        lines: ['Hello world!'],
        containsRtl: false,
        isBasicAscii: true,
      );
    });

    test('multiline text', () {
      testTextModelDataFromString(
        'Hello,\r\ndear friend\nHow\rare\r\nyou?',
        eol: '\r\n',
        lines: ['Hello,', 'dear friend', 'How', 'are', 'you?'],
        containsRtl: false,
        isBasicAscii: true,
      );
    });

    test('Non Basic ASCII 1', () {
      testTextModelDataFromString(
        'Hello,\nZürich',
        eol: '\n',
        lines: ['Hello,', 'Zürich'],
        containsRtl: false,
        isBasicAscii: false,
      );
    });

    test('containsRTL 1', () {
      testTextModelDataFromString(
        'Hello,\nזוהי עובדה מבוססת שדעתו',
        eol: '\n',
        lines: ['Hello,', 'זוהי עובדה מבוססת שדעתו'],
        containsRtl: true,
        isBasicAscii: false,
      );
    });

    test('containsRTL 2', () {
      testTextModelDataFromString(
        'Hello,\nهناك حقيقة مثبتة منذ زمن طويل',
        eol: '\n',
        lines: ['Hello,', 'هناك حقيقة مثبتة منذ زمن طويل'],
        containsRtl: true,
        isBasicAscii: false,
      );
    });
  });

  group('Editor Model - TextModel', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void testGuessIndentation(
      bool defaultInsertSpaces,
      int defaultTabSize,
      bool expectedInsertSpaces,
      int expectedTabSize,
      List<String> text, {
      String? reason,
    }) {
      final model = createTextModel(
        text.join('\n'),
        tabSize: defaultTabSize,
        insertSpaces: defaultInsertSpaces,
        detectIndentation: true,
      );
      final options = model.options;
      model.dispose();
      expect(
        (options.insertSpaces, options.tabSize),
        (expectedInsertSpaces, expectedTabSize),
        reason: reason,
      );
    }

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

    test('TextModel does not use events internally', () {
      // Make sure that all model parts receive text model events explicitly
      // to avoid that by any chance an outside listener receives events before
      // the parts and thus are able to access the text model in an inconsistent state.
      //
      // We simply check that there are no listeners attached to text model
      // after instantiation
      final textModel = createTextModel('');
      expect(textModel.hasListeners, false);
      textModel.dispose();
    });

    test('getValueLengthInRange', () {
      var m = createTextModel(
        'My First Line\r\nMy Second Line\r\nMy Third Line',
      );
      expect(m.getValueLengthInRange(const Range(1, 1, 1, 1)), ''.length);
      expect(m.getValueLengthInRange(const Range(1, 1, 1, 2)), 'M'.length);
      expect(m.getValueLengthInRange(const Range(1, 2, 1, 3)), 'y'.length);
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1, 14)),
        'My First Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1)),
        'My First Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 1)),
        'y First Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 2)),
        'y First Line\r\nM'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 1000)),
        'y First Line\r\nMy Second Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 3, 1)),
        'y First Line\r\nMy Second Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 3, 1000)),
        'y First Line\r\nMy Second Line\r\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000)),
        'My First Line\r\nMy Second Line\r\nMy Third Line'.length,
      );
      m.dispose();

      m = createTextModel('My First Line\nMy Second Line\nMy Third Line');
      expect(m.getValueLengthInRange(const Range(1, 1, 1, 1)), ''.length);
      expect(m.getValueLengthInRange(const Range(1, 1, 1, 2)), 'M'.length);
      expect(m.getValueLengthInRange(const Range(1, 2, 1, 3)), 'y'.length);
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1, 14)),
        'My First Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1)),
        'My First Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 1)),
        'y First Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 2)),
        'y First Line\nM'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 2, 1000)),
        'y First Line\nMy Second Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 3, 1)),
        'y First Line\nMy Second Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 2, 3, 1000)),
        'y First Line\nMy Second Line\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000)),
        'My First Line\nMy Second Line\nMy Third Line'.length,
      );
      m.dispose();
    });

    test('getValueLengthInRange different EOL', () {
      var m = createTextModel(
        'My First Line\r\nMy Second Line\r\nMy Third Line',
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1)),
        'My First Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1), .crlf),
        'My First Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1), .lf),
        'My First Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000)),
        'My First Line\r\nMy Second Line\r\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000), .crlf),
        'My First Line\r\nMy Second Line\r\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000), .lf),
        'My First Line\nMy Second Line\nMy Third Line'.length,
      );
      m.dispose();

      m = createTextModel('My First Line\nMy Second Line\nMy Third Line');
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1)),
        'My First Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1), .lf),
        'My First Line\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 2, 1), .crlf),
        'My First Line\r\n'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000)),
        'My First Line\nMy Second Line\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000), .lf),
        'My First Line\nMy Second Line\nMy Third Line'.length,
      );
      expect(
        m.getValueLengthInRange(const Range(1, 1, 1000, 1000), .crlf),
        'My First Line\r\nMy Second Line\r\nMy Third Line'.length,
      );
      m.dispose();
    });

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

    test('validatePosition', () {
      final m = createTextModel('line one\nline two');

      expect(m.validatePosition(const Position(0, 0)), const Position(1, 1));
      expect(m.validatePosition(const Position(0, 1)), const Position(1, 1));

      expect(m.validatePosition(const Position(1, 1)), const Position(1, 1));
      expect(m.validatePosition(const Position(1, 2)), const Position(1, 2));
      expect(m.validatePosition(const Position(1, 30)), const Position(1, 9));

      expect(m.validatePosition(const Position(2, 0)), const Position(2, 1));
      expect(m.validatePosition(const Position(2, 1)), const Position(2, 1));
      expect(m.validatePosition(const Position(2, 2)), const Position(2, 2));
      expect(m.validatePosition(const Position(2, 30)), const Position(2, 9));

      expect(m.validatePosition(const Position(3, 0)), const Position(2, 9));
      expect(m.validatePosition(const Position(3, 1)), const Position(2, 9));
      expect(m.validatePosition(const Position(3, 30)), const Position(2, 9));

      expect(m.validatePosition(const Position(30, 30)), const Position(2, 9));

      expect(
        // Upstream has -123.123 and -0.5 here, and other fractions below.
        m.validatePosition(const Position(-123, -1)),
        const Position(1, 1),
      );

      expect(
        m.validatePosition(const Position(0x1fffffffffffff, 0x1fffffffffffff)),
        const Position(2, 9),
      );
      expect(m.validatePosition(const Position(123, 47)), const Position(2, 9));

      m.dispose();
    });

    test('validatePosition around high-low surrogate pairs 1', () {
      final m = createTextModel('a📚b');

      expect(m.validatePosition(const Position(0, 0)), const Position(1, 1));
      expect(m.validatePosition(const Position(0, 1)), const Position(1, 1));
      expect(m.validatePosition(const Position(0, 7)), const Position(1, 1));

      expect(m.validatePosition(const Position(1, 1)), const Position(1, 1));
      expect(m.validatePosition(const Position(1, 2)), const Position(1, 2));
      expect(m.validatePosition(const Position(1, 3)), const Position(1, 2));
      expect(m.validatePosition(const Position(1, 4)), const Position(1, 4));
      expect(m.validatePosition(const Position(1, 5)), const Position(1, 5));
      expect(m.validatePosition(const Position(1, 30)), const Position(1, 5));

      expect(m.validatePosition(const Position(2, 0)), const Position(1, 5));
      expect(m.validatePosition(const Position(2, 1)), const Position(1, 5));
      expect(m.validatePosition(const Position(2, 2)), const Position(1, 5));
      expect(m.validatePosition(const Position(2, 30)), const Position(1, 5));

      expect(
        // Upstream has fractions here, as in the test before.
        m.validatePosition(const Position(-123, -1)),
        const Position(1, 1),
      );

      expect(
        m.validatePosition(const Position(0x1fffffffffffff, 0x1fffffffffffff)),
        const Position(1, 5),
      );
      expect(m.validatePosition(const Position(123, 47)), const Position(1, 5));

      m.dispose();
    });

    test('validatePosition around high-low surrogate pairs 2', () {
      final m = createTextModel('a📚📚b');

      expect(m.validatePosition(const Position(1, 1)), const Position(1, 1));
      expect(m.validatePosition(const Position(1, 2)), const Position(1, 2));
      expect(m.validatePosition(const Position(1, 3)), const Position(1, 2));
      expect(m.validatePosition(const Position(1, 4)), const Position(1, 4));
      expect(m.validatePosition(const Position(1, 5)), const Position(1, 4));
      expect(m.validatePosition(const Position(1, 6)), const Position(1, 6));
      expect(m.validatePosition(const Position(1, 7)), const Position(1, 7));

      m.dispose();
    });

    test('validateRange around high-low surrogate pairs 1', () {
      final m = createTextModel('a📚b');

      expect(m.validateRange(const Range(0, 0, 0, 1)), const Range(1, 1, 1, 1));
      expect(m.validateRange(const Range(0, 0, 0, 7)), const Range(1, 1, 1, 1));

      expect(m.validateRange(const Range(1, 1, 1, 1)), const Range(1, 1, 1, 1));
      expect(m.validateRange(const Range(1, 1, 1, 2)), const Range(1, 1, 1, 2));
      expect(m.validateRange(const Range(1, 1, 1, 3)), const Range(1, 1, 1, 4));
      expect(m.validateRange(const Range(1, 1, 1, 4)), const Range(1, 1, 1, 4));
      expect(m.validateRange(const Range(1, 1, 1, 5)), const Range(1, 1, 1, 5));

      expect(m.validateRange(const Range(1, 2, 1, 2)), const Range(1, 2, 1, 2));
      expect(m.validateRange(const Range(1, 2, 1, 3)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 2, 1, 4)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 2, 1, 5)), const Range(1, 2, 1, 5));

      expect(m.validateRange(const Range(1, 3, 1, 3)), const Range(1, 2, 1, 2));
      expect(m.validateRange(const Range(1, 3, 1, 4)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 3, 1, 5)), const Range(1, 2, 1, 5));

      expect(m.validateRange(const Range(1, 4, 1, 4)), const Range(1, 4, 1, 4));
      expect(m.validateRange(const Range(1, 4, 1, 5)), const Range(1, 4, 1, 5));

      expect(m.validateRange(const Range(1, 5, 1, 5)), const Range(1, 5, 1, 5));

      m.dispose();
    });

    test('validates nothing after it was disposed of, not in upstream', () {
      final m = createTextModel('ab')..dispose();
      for (final range in const [Range(1, 1, 1, 1), Range(1, 1, 1, 2)]) {
        expect(() => m.isValidRange(range), throwsA(isA<BugIndicatingError>()));
        expect(
          () => m.validateRange(range),
          throwsA(isA<BugIndicatingError>()),
        );
        expect(
          () => m.validatePosition(range.endPosition),
          throwsA(isA<BugIndicatingError>()),
        );
      }
    });

    test('validates as in the lines after each edit, not in upstream', () {
      final random = Random(1);
      const parts = ['a', 'xyz', '📚', '\ud83d', '\udcda', '\n', '\r\n', ''];
      String text(int length) =>
          [for (var i = 0; i < length; i++) parts[random.nextInt(parts.length)]]
              .join();

      for (var round = 0; round < 20; round++) {
        final m = createTextModel(text(30));
        for (var edit = 0; edit < 8; edit++) {
          final lines = m.getLinesContent();
          final longest = lines.map((line) => line.length).reduce(max);
          final all = [
            for (var line = 0; line <= lines.length + 1; line++)
              for (var column = -1; column <= longest + 3; column++)
                Position(line, column),
          ];
          Position inText(Position p) => p.lineNumber < 1
              ? const Position(1, 1)
              : p.lineNumber > lines.length
              ? Position(lines.length, lines.last.length + 1)
              : Position(
                  p.lineNumber,
                  p.column.clamp(1, lines[p.lineNumber - 1].length + 1),
                );
          bool isAfterHigh(Position p) =>
              p.column > 1 &&
              isHighSurrogate(lines[p.lineNumber - 1].codeUnitAt(p.column - 2));
          bool isInPair(Position p) =>
              isAfterHigh(p) && p.column <= lines[p.lineNumber - 1].length;

          for (final position in all) {
            final p = inText(position);
            expect(
              m.validatePosition(position),
              isInPair(p) ? p.delta(0, -1) : p,
              reason: '$position in $lines',
            );
          }
          for (var i = 0; i < 200; i++) {
            final range = Range.fromPositions(
              all[random.nextInt(all.length)],
              all[random.nextInt(all.length)],
            );
            final start = inText(range.startPosition);
            final end = inText(range.endPosition);
            final isValid =
                start == range.startPosition &&
                end == range.endPosition &&
                !isAfterHigh(start) &&
                !isInPair(end);
            final reason = '$range in $lines';
            expect(m.isValidRange(range), isValid, reason: reason);
            expect(
              m.validateRange(range),
              start == end && isAfterHigh(start)
                  ? Range.fromPositions(start.delta(0, -1))
                  : Range.fromPositions(
                      isAfterHigh(start) ? start.delta(0, -1) : start,
                      isInPair(end) ? end.delta(0, 1) : end,
                    ),
              reason: reason,
            );
          }

          final start = random.nextInt(m.getValueLength() + 1);
          final end = min(start + random.nextInt(4), m.getValueLength());
          m.applyEdits([
            SingleEditOperation(
              range: Range.fromPositions(
                m.getPositionAt(start),
                m.getPositionAt(end),
              ),
              text: text(random.nextInt(4)),
            ),
          ]);
        }
        m.dispose();
      }
    });

    test('validateRange around high-low surrogate pairs 2', () {
      final m = createTextModel('a📚📚b');

      expect(m.validateRange(const Range(0, 0, 0, 1)), const Range(1, 1, 1, 1));
      expect(m.validateRange(const Range(0, 0, 0, 7)), const Range(1, 1, 1, 1));

      expect(m.validateRange(const Range(1, 1, 1, 1)), const Range(1, 1, 1, 1));
      expect(m.validateRange(const Range(1, 1, 1, 2)), const Range(1, 1, 1, 2));
      expect(m.validateRange(const Range(1, 1, 1, 3)), const Range(1, 1, 1, 4));
      expect(m.validateRange(const Range(1, 1, 1, 4)), const Range(1, 1, 1, 4));
      expect(m.validateRange(const Range(1, 1, 1, 5)), const Range(1, 1, 1, 6));
      expect(m.validateRange(const Range(1, 1, 1, 6)), const Range(1, 1, 1, 6));
      expect(m.validateRange(const Range(1, 1, 1, 7)), const Range(1, 1, 1, 7));

      expect(m.validateRange(const Range(1, 2, 1, 2)), const Range(1, 2, 1, 2));
      expect(m.validateRange(const Range(1, 2, 1, 3)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 2, 1, 4)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 2, 1, 5)), const Range(1, 2, 1, 6));
      expect(m.validateRange(const Range(1, 2, 1, 6)), const Range(1, 2, 1, 6));
      expect(m.validateRange(const Range(1, 2, 1, 7)), const Range(1, 2, 1, 7));

      expect(m.validateRange(const Range(1, 3, 1, 3)), const Range(1, 2, 1, 2));
      expect(m.validateRange(const Range(1, 3, 1, 4)), const Range(1, 2, 1, 4));
      expect(m.validateRange(const Range(1, 3, 1, 5)), const Range(1, 2, 1, 6));
      expect(m.validateRange(const Range(1, 3, 1, 6)), const Range(1, 2, 1, 6));
      expect(m.validateRange(const Range(1, 3, 1, 7)), const Range(1, 2, 1, 7));

      expect(m.validateRange(const Range(1, 4, 1, 4)), const Range(1, 4, 1, 4));
      expect(m.validateRange(const Range(1, 4, 1, 5)), const Range(1, 4, 1, 6));
      expect(m.validateRange(const Range(1, 4, 1, 6)), const Range(1, 4, 1, 6));
      expect(m.validateRange(const Range(1, 4, 1, 7)), const Range(1, 4, 1, 7));

      expect(m.validateRange(const Range(1, 5, 1, 5)), const Range(1, 4, 1, 4));
      expect(m.validateRange(const Range(1, 5, 1, 6)), const Range(1, 4, 1, 6));
      expect(m.validateRange(const Range(1, 5, 1, 7)), const Range(1, 4, 1, 7));

      expect(m.validateRange(const Range(1, 6, 1, 6)), const Range(1, 6, 1, 6));
      expect(m.validateRange(const Range(1, 6, 1, 7)), const Range(1, 6, 1, 7));

      expect(m.validateRange(const Range(1, 7, 1, 7)), const Range(1, 7, 1, 7));

      m.dispose();
    });

    test('modifyPosition', () {
      final m = createTextModel('line one\nline two');
      expect(m.modifyPosition(const Position(1, 1), 0), const Position(1, 1));
      expect(m.modifyPosition(const Position(0, 0), 0), const Position(1, 1));
      expect(m.modifyPosition(const Position(30, 1), 0), const Position(2, 9));

      expect(m.modifyPosition(const Position(1, 1), 17), const Position(2, 9));
      expect(m.modifyPosition(const Position(1, 1), 1), const Position(1, 2));
      expect(m.modifyPosition(const Position(1, 1), 3), const Position(1, 4));
      expect(m.modifyPosition(const Position(1, 2), 10), const Position(2, 3));
      expect(m.modifyPosition(const Position(1, 5), 13), const Position(2, 9));
      expect(m.modifyPosition(const Position(1, 2), 16), const Position(2, 9));

      expect(m.modifyPosition(const Position(2, 9), -17), const Position(1, 1));
      expect(m.modifyPosition(const Position(1, 2), -1), const Position(1, 1));
      expect(m.modifyPosition(const Position(1, 4), -3), const Position(1, 1));
      expect(m.modifyPosition(const Position(2, 3), -10), const Position(1, 2));
      expect(m.modifyPosition(const Position(2, 9), -13), const Position(1, 5));
      expect(m.modifyPosition(const Position(2, 9), -16), const Position(1, 2));

      expect(m.modifyPosition(const Position(1, 2), 17), const Position(2, 9));
      expect(m.modifyPosition(const Position(1, 2), 100), const Position(2, 9));

      expect(m.modifyPosition(const Position(1, 2), -2), const Position(1, 1));
      expect(
        m.modifyPosition(const Position(1, 2), -100),
        const Position(1, 1),
      );
      expect(
        m.modifyPosition(const Position(2, 2), -100),
        const Position(1, 1),
      );
      expect(m.modifyPosition(const Position(2, 9), -18), const Position(1, 1));

      m.dispose();
    });

    test('normalizeIndentation 1', () {
      final model = createTextModel('', insertSpaces: false);

      expect(model.normalizeIndentation('\t'), '\t');
      expect(model.normalizeIndentation('    '), '\t');
      expect(model.normalizeIndentation('   '), '   ');
      expect(model.normalizeIndentation('  '), '  ');
      expect(model.normalizeIndentation(' '), ' ');
      expect(model.normalizeIndentation(''), '');
      expect(model.normalizeIndentation(' \t    '), '\t\t');
      expect(model.normalizeIndentation(' \t   '), '\t   ');
      expect(model.normalizeIndentation(' \t  '), '\t  ');
      expect(model.normalizeIndentation(' \t '), '\t ');
      expect(model.normalizeIndentation(' \t'), '\t');

      expect(model.normalizeIndentation('\ta'), '\ta');
      expect(model.normalizeIndentation('    a'), '\ta');
      expect(model.normalizeIndentation('   a'), '   a');
      expect(model.normalizeIndentation('  a'), '  a');
      expect(model.normalizeIndentation(' a'), ' a');
      expect(model.normalizeIndentation('a'), 'a');
      expect(model.normalizeIndentation(' \t    a'), '\t\ta');
      expect(model.normalizeIndentation(' \t   a'), '\t   a');
      expect(model.normalizeIndentation(' \t  a'), '\t  a');
      expect(model.normalizeIndentation(' \t a'), '\t a');
      expect(model.normalizeIndentation(' \ta'), '\ta');

      model.dispose();
    });

    test('normalizeIndentation 2', () {
      final model = createTextModel('');

      expect(model.normalizeIndentation('\ta'), '    a');
      expect(model.normalizeIndentation('    a'), '    a');
      expect(model.normalizeIndentation('   a'), '   a');
      expect(model.normalizeIndentation('  a'), '  a');
      expect(model.normalizeIndentation(' a'), ' a');
      expect(model.normalizeIndentation('a'), 'a');
      expect(model.normalizeIndentation(' \t    a'), '        a');
      expect(model.normalizeIndentation(' \t   a'), '       a');
      expect(model.normalizeIndentation(' \t  a'), '      a');
      expect(model.normalizeIndentation(' \t a'), '     a');
      expect(model.normalizeIndentation(' \ta'), '    a');

      model.dispose();
    });

    test('getLineFirstNonWhitespaceColumn', () {
      final model = createTextModel(
        [
          'asd',
          ' asd',
          '\tasd',
          '  asd',
          '\t\tasd',
          ' ',
          '  ',
          '\t',
          '\t\t',
          '  \tasd',
          '',
          '',
        ].join('\n'),
      );

      expect(model.getLineFirstNonWhitespaceColumn(1), 1, reason: '1');
      expect(model.getLineFirstNonWhitespaceColumn(2), 2, reason: '2');
      expect(model.getLineFirstNonWhitespaceColumn(3), 2, reason: '3');
      expect(model.getLineFirstNonWhitespaceColumn(4), 3, reason: '4');
      expect(model.getLineFirstNonWhitespaceColumn(5), 3, reason: '5');
      expect(model.getLineFirstNonWhitespaceColumn(6), 0, reason: '6');
      expect(model.getLineFirstNonWhitespaceColumn(7), 0, reason: '7');
      expect(model.getLineFirstNonWhitespaceColumn(8), 0, reason: '8');
      expect(model.getLineFirstNonWhitespaceColumn(9), 0, reason: '9');
      expect(model.getLineFirstNonWhitespaceColumn(10), 4, reason: '10');
      expect(model.getLineFirstNonWhitespaceColumn(11), 0, reason: '11');
      expect(model.getLineFirstNonWhitespaceColumn(12), 0, reason: '12');

      model.dispose();
    });

    test('getLineLastNonWhitespaceColumn', () {
      final model = createTextModel(
        [
          'asd',
          'asd ',
          'asd\t',
          'asd  ',
          'asd\t\t',
          ' ',
          '  ',
          '\t',
          '\t\t',
          'asd  \t',
          '',
          '',
        ].join('\n'),
      );

      expect(model.getLineLastNonWhitespaceColumn(1), 4, reason: '1');
      expect(model.getLineLastNonWhitespaceColumn(2), 4, reason: '2');
      expect(model.getLineLastNonWhitespaceColumn(3), 4, reason: '3');
      expect(model.getLineLastNonWhitespaceColumn(4), 4, reason: '4');
      expect(model.getLineLastNonWhitespaceColumn(5), 4, reason: '5');
      expect(model.getLineLastNonWhitespaceColumn(6), 0, reason: '6');
      expect(model.getLineLastNonWhitespaceColumn(7), 0, reason: '7');
      expect(model.getLineLastNonWhitespaceColumn(8), 0, reason: '8');
      expect(model.getLineLastNonWhitespaceColumn(9), 0, reason: '9');
      expect(model.getLineLastNonWhitespaceColumn(10), 4, reason: '10');
      expect(model.getLineLastNonWhitespaceColumn(11), 0, reason: '11');
      expect(model.getLineLastNonWhitespaceColumn(12), 0, reason: '12');

      model.dispose();
    });

    test('issue #168836: updating tabSize should also update indentSize when indentSize is set to "tabSize"', () {
      final m = createTextModel('some text', tabSize: 2, indentSize: .tabSize);
      expect(m.options.tabSize, 2);
      expect(m.options.indentSize, 2);
      expect(m.options.originalIndentSize, IndentSize.tabSize);
      m.updateOptions(tabSize: 4);
      expect(m.options.tabSize, 4);
      expect(m.options.indentSize, 4);
      expect(m.options.originalIndentSize, IndentSize.tabSize);
      m.dispose();
    });
  });

  group('TextModel.mightContainRTL', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('nope', () {
      final model = createTextModel('hello world!');
      expect(model.mightContainRtl, false);
      model.dispose();
    });

    test('yes', () {
      final model = createTextModel('Hello,\nזוהי עובדה מבוססת שדעתו');
      expect(model.mightContainRtl, true);
      model.dispose();
    });

    test('setValue resets 1', () {
      final model = createTextModel('hello world!');
      expect(model.mightContainRtl, false);
      model.setValue('Hello,\nזוהי עובדה מבוססת שדעתו');
      expect(model.mightContainRtl, true);
      model.dispose();
    });

    test('setValue resets 2', () {
      final model = createTextModel('Hello,\nهناك حقيقة مثبتة منذ زمن طويل');
      expect(model.mightContainRtl, true);
      model.setValue('hello world!');
      expect(model.mightContainRtl, false);
      model.dispose();
    });
  });

  group('TextModel.createSnapshot', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('empty file', () {
      final model = createTextModel('');
      final snapshot = model.createSnapshot();
      expect(snapshot.read(), null);
      model.dispose();
    });

    test('file with BOM', () {
      final model = createTextModel('${utf8BomCharacter}Hello');
      expect(model.getLineContent(1), 'Hello');
      final snapshot = model.createSnapshot(preserveBom: true);
      expect(snapshot.read(), '${utf8BomCharacter}Hello');
      expect(snapshot.read(), null);
      model.dispose();
    });

    test('regular file', () {
      final model = createTextModel(
        'My First Line\n\t\tMy Second Line\n    Third Line\n\n1',
      );
      final snapshot = model.createSnapshot();
      expect(
        snapshot.read(),
        'My First Line\n\t\tMy Second Line\n    Third Line\n\n1',
      );
      expect(snapshot.read(), null);
      model.dispose();
    });

    test('large file', () {
      final text = List.filled(
        1000,
        'Just some text that is a bit long such that it can consume some memory',
      ).join('\n');
      final model = createTextModel(text);
      final snapshot = model.createSnapshot();

      // 70999 length => at most 2 read calls are necessary
      final parts = [snapshot.read()!];
      if (snapshot.read() case final second?) {
        parts.add(second);
        expect(snapshot.read(), null);
      }
      expect(parts.join(), text);
      model.dispose();
    });
  });

  String valueOf(ITextBufferFactory factory) =>
      factory.create(.lf).getLinesContent().join('|');

  group('createTextBufferFactoryFromStream', () {
    test('joins the chunks, also inside of a line ending', () async {
      final factory = await createTextBufferFactoryFromStream(
        Stream.fromIterable(['a\r', '\nb\ud83d', '\ude00']),
      );
      final buffer = factory.create(.lf);
      expect(buffer.eol, '\r\n');
      expect(buffer.getLinesContent(), ['a', 'b😀']);
    });

    test('keeps the byte order mark of the first chunk', () async {
      final factory = await createTextBufferFactoryFromStream(
        Stream.fromIterable(['\ufeffa', 'b']),
      );
      final buffer = factory.create(.lf);
      expect(buffer.bom, '\ufeff');
      expect(buffer.getLineContent(1), 'ab');
    });

    test('gives an error of the stream on', () async {
      final controller = StreamController<String>()
        ..add('a')
        ..addError(const FormatException('no'))
        ..add('b');
      await expectLater(
        createTextBufferFactoryFromStream(controller.stream),
        throwsFormatException,
      );
      expect(controller.hasListener, isFalse);
      await controller.close();
    });

    test('takes a stream without a text', () async {
      expect(
        valueOf(await createTextBufferFactoryFromStream(const Stream.empty())),
        '',
      );
    });
  });

  test('createTextBufferFactoryFromSnapshot reads to the end', () {
    expect(
      valueOf(
        createTextBufferFactoryFromSnapshot(_Snapshot(['a', '', 'b\n', 'c'])),
      ),
      'ab|c',
    );
    expect(valueOf(createTextBufferFactoryFromSnapshot(_Snapshot([]))), '');
  });

  test('indentOfLine counts spaces and tabs', () {
    expect(indentOfLine(''), 0);
    expect(indentOfLine('a \t'), 0);
    expect(indentOfLine(' \t a '), 3);
    expect(indentOfLine('\t\t'), 2);
    expect(indentOfLine('\u00a0a'), 0);
  });

  group('getLineTokensWithInjections', () {
    const red = TokenMetadata(3 << kForegroundOffset);
    const blue = TokenMetadata(5 << kForegroundOffset);
    final tokens = LineTokens.fromTextAndMetadata(const [
      (text: 'ab', metadata: red),
      (text: 'c', metadata: blue),
    ], TestLanguageIdCodec());

    List<(String, int)> describe(LineTokens tokens) => [
      for (var i = 0; i < tokens.count; i++)
        (tokens.getTokenText(i), tokens.getMetadata(i) as int),
    ];

    test('returns the tokens of a line without injected texts', () {
      expect(getLineTokensWithInjections(tokens, null, null), same(tokens));
      expect(getLineTokensWithInjections(tokens, [], []), same(tokens));
    });

    test('puts each text at its offset', () {
      final result = getLineTokensWithInjections(
        tokens,
        [
          const InjectedTextOptions(content: 'x'),
          InjectedTextOptions(
            content: 'yz!',
            tokens: TokenArray([
              const TokenInfo(1, blue),
              const TokenInfo(2, red),
            ]),
          ),
        ],
        [1, 3],
      );
      expect(result.lineContent, 'axbcyz!');
      expect(describe(result), [
        ('a', red as int),
        ('x', LineTokens.defaultTokenMetadata as int),
        ('b', red as int),
        ('c', blue as int),
        ('y', blue as int),
        ('z!', red as int),
      ]);
    });
  });
}

class _Snapshot(final List<String> _chunks) implements ITextSnapshot {
  int _index = 0;

  @override
  String? read() => _index < _chunks.length ? _chunks[_index++] : null;
}
