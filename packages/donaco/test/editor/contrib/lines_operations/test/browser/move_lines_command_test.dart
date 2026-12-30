// Upstream: src/vs/editor/contrib/linesOperations/test/browser/moveLinesCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/move_lines_command.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_command.dart';

void _test(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, {
  required bool isMovingDown,
  EditorAutoIndentStrategy autoIndent = .full,
  LanguageConfiguration? configuration,
}) => testCommand(
  lines,
  selection,
  (configurations, selection) => MoveLinesCommand(
    selection,
    configurations,
    isMovingDown: isMovingDown,
    autoIndent: autoIndent,
  ),
  expectedLines,
  expectedSelection,
  configuration: configuration,
);

void testMoveLinesDownCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => _test(
  lines,
  selection,
  expectedLines,
  expectedSelection,
  isMovingDown: true,
  autoIndent: .advanced,
);

void testMoveLinesUpCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => _test(
  lines,
  selection,
  expectedLines,
  expectedSelection,
  isMovingDown: false,
  autoIndent: .advanced,
);

void testMoveLinesDownWithIndentCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, {
  LanguageConfiguration? configuration,
}) => _test(
  lines,
  selection,
  expectedLines,
  expectedSelection,
  isMovingDown: true,
  configuration: configuration,
);

void testMoveLinesUpWithIndentCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, {
  LanguageConfiguration? configuration,
}) => _test(
  lines,
  selection,
  expectedLines,
  expectedSelection,
  isMovingDown: false,
  configuration: configuration,
);

final indentRules = LanguageConfiguration(
  indentationRules: IndentationRule(
    decreaseIndentPattern: RegExp(
      r'''^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    ),
    increaseIndentPattern: RegExp(
      r'''(\{[^}"'`]*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$''',
    ),
    indentNextLinePattern: RegExp(
      r'''^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$)''',
    ),
    unIndentedLinePattern: RegExp(
      r'''^(?!.*([;{}]|\S:)\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!.*(\{[^}"']*|\([^)"']*|\[[^\]"']*|^\s*(\{\}|\(\)|\[\]|(case\b.*|default):))\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*((?!\S.*\/[*]).*[*]\/\s*)?[})\]]|^\s*(case\b.*|default):\s*(\/\/.*|\/[*].*[*]\/\s*)?$)(?!^\s*(for|while|if|else)\b(?!.*[;{}]\s*(\/\/.*|\/[*].*[*]\/\s*)?$))''',
    ),
  ),
);

final enterRules = LanguageConfiguration(
  indentationRules: IndentationRule(
    decreaseIndentPattern: RegExp(r'^\s*\[$'),
    increaseIndentPattern: RegExp(r'^\s*\]$'),
  ),
  brackets: const [(open: '{', close: '}')],
);

void main() {
  group('Editor Contrib - Move Lines Command', () {
    test('move first up / last down disabled', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
      );

      testMoveLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 1, 5, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 1, 5, 1),
      );
    });

    test('move first line down', () {
      testMoveLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 4, 1, 1),
        ['second line', 'first', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 4, 2, 1),
      );
    });

    test('move 2nd line up', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 2, 1),
        ['second line', 'first', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
      );
    });

    test('issue #1322a: move 2nd line up', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 12, 2, 12),
        ['second line', 'first', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 12, 1, 12),
      );
    });

    test('issue #1322b: move last line up', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 6, 5, 6),
        ['first', 'second line', 'third line', 'fifth', 'fourth line'],
        const Selection(4, 6, 4, 6),
      );
    });

    test('issue #1322c: move last line selected up', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 6, 5, 1),
        ['first', 'second line', 'third line', 'fifth', 'fourth line'],
        const Selection(4, 6, 4, 1),
      );
    });

    test('move last line up', () {
      testMoveLinesUpCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(5, 1, 5, 1),
        ['first', 'second line', 'third line', 'fifth', 'fourth line'],
        const Selection(4, 1, 4, 1),
      );
    });

    test('move 4th line down', () {
      testMoveLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(4, 1, 4, 1),
        ['first', 'second line', 'third line', 'fifth', 'fourth line'],
        const Selection(5, 1, 5, 1),
      );
    });

    test('move multiple lines down', () {
      testMoveLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(4, 4, 2, 2),
        ['first', 'fifth', 'second line', 'third line', 'fourth line'],
        const Selection(5, 4, 3, 2),
      );
    });

    test('invisible selection is ignored', () {
      testMoveLinesDownCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 1, 1),
        ['second line', 'first', 'third line', 'fourth line', 'fifth'],
        const Selection(3, 1, 2, 1),
      );
    });
  });

  group('Editor contrib - Move Lines Command honors Indentation Rules', () {
    test('issue #117255: moving lines preserves a selection ending at the next line', () {
      const originalLines = ['foo;', '', 'foo: {', '}'];
      const movedLines = ['foo: {', '    foo;', '    ', '}'];

      for (final (originalSelection, movedSelection) in const [
        (Selection(1, 1, 3, 1), Selection(2, 5, 4, 1)),
        (Selection(3, 1, 1, 1), Selection(4, 1, 2, 5)),
      ]) {
        testMoveLinesDownWithIndentCommand(
          originalLines,
          originalSelection,
          movedLines,
          movedSelection,
          configuration: indentRules,
        );
        testMoveLinesUpWithIndentCommand(
          movedLines,
          movedSelection,
          originalLines,
          originalSelection,
          configuration: indentRules,
        );
      }
    });

    test(
      'moving lines preserves a selection ending within removed indentation',
      () {
        testMoveLinesUpWithIndentCommand(
          ['if (true) {', '    foo;', '    bar;', '}'],
          const Selection(2, 5, 3, 3),
          ['foo;', 'bar;', 'if (true) {', '}'],
          const Selection(1, 1, 2, 2),
          configuration: indentRules,
        );
      },
    );

    // https://github.com/microsoft/vscode/issues/28552#issuecomment-307862797
    test('first line indentation adjust to 0', () {
      testMoveLinesUpWithIndentCommand(
        ['class X {', '\tz = 2', '}'],
        const Selection(2, 1, 2, 1),
        ['z = 2', 'class X {', '}'],
        const Selection(1, 1, 1, 1),
        configuration: indentRules,
      );
    });

    // https://github.com/microsoft/vscode/issues/28552#issuecomment-307867717
    test('move lines across block', () {
      testMoveLinesDownWithIndentCommand(
        [
          'const value = 2;',
          'const standardLanguageDescriptions = [',
          '    {',
          '        diagnosticSource: \'js\',',
          '    }',
          '];',
        ],
        const Selection(1, 1, 1, 1),
        [
          'const standardLanguageDescriptions = [',
          '    const value = 2;',
          '    {',
          '        diagnosticSource: \'js\',',
          '    }',
          '];',
        ],
        const Selection(2, 5, 2, 5),
        configuration: indentRules,
      );
    });

    test(
      'move line should still work as before if there is no indentation rules',
      () {
        testMoveLinesUpWithIndentCommand(
          [
            'if (true) {',
            '    var task = new Task(() => {',
            '        var work = 1234;',
            '    });',
            '}',
          ],
          const Selection(3, 1, 3, 1),
          [
            'if (true) {',
            '        var work = 1234;',
            '    var task = new Task(() => {',
            '    });',
            '}',
          ],
          const Selection(2, 1, 2, 1),
        );
      },
    );
  });

  group('Editor - contrib - Move Lines Command honors onEnter Rules', () {
    test('issue #54829. move block across block', () {
      testMoveLinesDownWithIndentCommand(
        [
          'if (true) {',
          '    if (false) {',
          '        if (1) {',
          '            console.log(\'b\');',
          '        }',
          '        console.log(\'a\');',
          '    }',
          '}',
        ],
        const Selection(3, 9, 5, 10),
        [
          'if (true) {',
          '    if (false) {',
          '        console.log(\'a\');',
          '        if (1) {',
          '            console.log(\'b\');',
          '        }',
          '    }',
          '}',
        ],
        const Selection(4, 9, 6, 10),
        configuration: enterRules,
      );
    });
  });
}
