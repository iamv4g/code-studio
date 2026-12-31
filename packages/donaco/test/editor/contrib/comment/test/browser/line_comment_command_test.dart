// Upstream: src/vs/editor/contrib/comment/test/browser/lineCommentCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/contrib/comment/browser/line_comment_command.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_code_editor.dart';
import '../../../../test/browser/test_command.dart';
import '../../../../test/common/core/test_language_id_codec.dart';
import '../../../../test/common/test_tokenization_support.dart';

/// Runs [changeLineComments] for one cursor, as upstream's `LineCommentCommand`.
class _LineComments(
  final ILanguageConfigurationService _configurations,
  final Selection _selection, {
  required final LineCommentAction _action,
  required final bool _insertSpace,
  required final bool _ignoreEmptyLines,
}) implements ICommand {
  late final List<Selection> _selections;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final (:edits, :selections) = changeLineComments(
      model,
      [_selection],
      _configurations,
      action: _action,
      indentSize: 4,
      options: EditorCommentsOptions(
        insertSpace: _insertSpace,
        ignoreEmptyLines: _ignoreEmptyLines,
      ),
    );
    _selections = selections!;
    for (final SingleEditOperation(:range, :text) in edits) {
      builder.addEditOperation(range, text);
    }
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => _selections.single;
}

typedef _TestCommand = void Function(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
);

_TestCommand _createTestCommandHelper(
  CommentRule comments, {
  LineCommentAction action = .toggle,
  bool insertSpace = true,
  bool ignoreEmptyLines = true,
}) =>
    (lines, selection, expectedLines, expectedSelection) => testCommand(
      lines,
      selection,
      (configurations, selection) => _LineComments(
        configurations,
        selection,
        action: action,
        insertSpace: insertSpace,
        ignoreEmptyLines: ignoreEmptyLines,
      ),
      expectedLines,
      expectedSelection,
      configuration: LanguageConfiguration(comments: comments),
    );

Matcher _isResult({required bool removes, required List<int?> offsets}) =>
    isA<({bool removes, List<int?> offsets})>()
        .having((it) => it.removes, 'removes', removes)
        .having((it) => it.offsets, 'offsets', offsets);

void main() {
  group('Editor Contrib - Line Comment Command', () {
    final testLineCommentCommand = _createTestCommandHelper(
      const CommentRule(
        lineComment: LineCommentConfig(comment: '!@#'),
        blockComment: (open: '<!@#', close: '#@!>'),
      ),
    );

    final testAddLineCommentCommand = _createTestCommandHelper(
      const CommentRule(
        lineComment: LineCommentConfig(comment: '!@#'),
        blockComment: (open: '<!@#', close: '#@!>'),
      ),
      action: .add,
    );

    final testLineCommentCommandTokenFirstColumn = _createTestCommandHelper(
      const CommentRule(
        lineComment: LineCommentConfig(comment: '!@#', noIndent: true),
        blockComment: (open: '<!@#', close: '#@!>'),
      ),
    );

    test('comment single line', () {
      testLineCommentCommand(
        const ['some text', '\tsome more text'],
        const Selection(1, 1, 1, 1),
        const ['!@# some text', '\tsome more text'],
        const Selection(1, 5, 1, 5),
      );
    });

    test('case insensitive', () {
      final testLineCommentCommand = _createTestCommandHelper(
        const CommentRule(lineComment: LineCommentConfig(comment: 'rem')),
      );

      testLineCommentCommand(
        const ['REM some text'],
        const Selection(1, 1, 1, 1),
        const ['some text'],
        const Selection(1, 1, 1, 1),
      );
    });

    test('comment with token column fixed', () {
      testLineCommentCommandTokenFirstColumn(
        const ['some text', '\tsome more text'],
        const Selection(2, 1, 2, 1),
        const ['some text', '!@# \tsome more text'],
        const Selection(2, 5, 2, 5),
      );
    });

    test('_analyzeLines', () {
      // Upstream gives each line a token of its own, which no caller does. Here each
      // call has one, for the lines that have it there.
      ({bool removes, List<int?> offsets}) analyze(
        List<String> lines,
        String token,
      ) => analyzeLines(
        lines,
        token,
        toggles: true,
        noIndent: false,
        ignoreEmptyLines: true,
      );

      // Null is a line that is ignored.
      expect(
        analyze(['\t\t', '    ', '    c', '\t\td'], '!@#'),
        _isResult(removes: false, offsets: [null, null, 4, 2]),
      );
      final lines = ['\t\t', '    rem ', '    !@# c', '\t\t!@#d'];
      expect(
        analyze(lines.sublist(0, 2), 'rem'),
        _isResult(removes: true, offsets: [null, 4]),
      );
      expect(
        analyze([lines[0], ...lines.sublist(2)], '!@#'),
        _isResult(removes: true, offsets: [null, 4, 2]),
      );

      int length(int line, String token, int offset) =>
          commentLengthAt(lines[line], token, offset, withSpace: true);
      expect(length(1, 'rem', 4), 4);
      expect(length(2, '!@#', 4), 4);
      expect(length(3, '!@#', 2), 3);
    });

    test('_normalizeInsertionPoint', () {
      void runTest(
        List<Object> mixed,
        int tabSize,
        List<int> expected,
        String testName,
      ) {
        final offsets = <int?>[...mixed.whereType<int>()];
        alignOffsets([...mixed.whereType<String>()], offsets, tabSize);
        expect(offsets, expected, reason: testName);
      }

      // Bug 16696:[comment] comments not aligned in this case
      runTest(['  XX', 2, '    YY', 4], 4, [0, 0], 'Bug 16696');

      runTest(
        ['\t\t\tXX', 3, '    \tYY', 5, '        ZZ', 8, '\t\tTT', 2],
        4,
        [2, 5, 8, 2],
        'Test1',
      );

      runTest(
        [
          '\t\t\t   XX',
          6,
          '    \t\t\t\tYY',
          8,
          '        ZZ',
          8,
          '\t\t    TT',
          6,
        ],
        4,
        [2, 5, 8, 2],
        'Test2',
      );

      runTest(
        ['\t\t', 2, '\t\t\t', 3, '\t\t\t\t', 4, '\t\t\t', 3],
        4,
        [2, 2, 2, 2],
        'Test3',
      );

      runTest(
        ['\t\t', 2, '\t\t\t', 3, '\t\t\t\t', 4, '\t\t\t', 3, '    ', 4],
        2,
        [2, 2, 2, 2, 4],
        'Test4',
      );

      runTest(
        ['\t\t', 2, '\t\t\t', 3, '\t\t\t\t', 4, '\t\t\t', 3, '    ', 4],
        4,
        [1, 1, 1, 1, 4],
        'Test5',
      );

      runTest(
        [' \t', 2, '  \t', 3, '   \t', 4, '    ', 4, '\t', 1],
        4,
        [2, 3, 4, 4, 1],
        'Test6',
      );

      runTest(
        [' \t\t', 3, '  \t\t', 4, '   \t\t', 5, '    \t', 5, '\t', 1],
        4,
        [2, 3, 4, 4, 1],
        'Test7',
      );

      runTest(['\t', 1, '    ', 4], 4, [1, 4], 'Test8:4');
      runTest(['\t', 1, '   ', 3], 4, [0, 0], 'Test8:3');
      runTest(['\t', 1, '  ', 2], 4, [0, 0], 'Test8:2');
      runTest(['\t', 1, ' ', 1], 4, [0, 0], 'Test8:1');
      runTest(['\t', 1, '', 0], 4, [0, 0], 'Test8:0');
    });

    test('detects indentation', () {
      testLineCommentCommand(
        const ['\tsome text', '\tsome more text'],
        const Selection(2, 2, 1, 1),
        const ['\t!@# some text', '\t!@# some more text'],
        const Selection(2, 2, 1, 1),
      );
    });

    test('detects mixed indentation', () {
      testLineCommentCommand(
        const ['\tsome text', '    some more text'],
        const Selection(2, 2, 1, 1),
        const ['\t!@# some text', '    !@# some more text'],
        const Selection(2, 2, 1, 1),
      );
    });

    test('ignores whitespace lines', () {
      testLineCommentCommand(
        const ['\tsome text', '\t   ', '', '\tsome more text'],
        const Selection(4, 2, 1, 1),
        const ['\t!@# some text', '\t   ', '', '\t!@# some more text'],
        const Selection(4, 2, 1, 1),
      );
    });

    test('removes its own', () {
      testLineCommentCommand(
        const ['\t!@# some text', '\t   ', '\t\t!@# some more text'],
        const Selection(3, 2, 1, 1),
        const ['\tsome text', '\t   ', '\t\tsome more text'],
        const Selection(3, 2, 1, 1),
      );
    });

    test('works in only whitespace', () {
      testLineCommentCommand(
        const ['\t    ', '\t', '\t\tsome more text'],
        const Selection(3, 1, 1, 1),
        const ['\t!@#     ', '\t!@# ', '\t\tsome more text'],
        const Selection(3, 1, 1, 1),
      );
    });

    test('bug 9697 - whitespace before comment token', () {
      testLineCommentCommand(
        const ['\t !@#first', '\tsecond line'],
        const Selection(1, 1, 1, 1),
        const ['\t first', '\tsecond line'],
        const Selection(1, 1, 1, 1),
      );
    });

    test('bug 10162 - line comment before caret', () {
      testLineCommentCommand(
        const ['first!@#', '\tsecond line'],
        const Selection(1, 1, 1, 1),
        const ['!@# first!@#', '\tsecond line'],
        const Selection(1, 5, 1, 5),
      );
    });

    test('comment single line - leading whitespace', () {
      testLineCommentCommand(
        const ['first!@#', '\tsecond line'],
        const Selection(2, 3, 2, 1),
        const ['first!@#', '\t!@# second line'],
        const Selection(2, 7, 2, 1),
      );
    });

    test('ignores invisible selection', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 1, 1),
        const [
          '!@# first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 1, 1, 5),
      );
    });

    test('multiple lines', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 4, 1, 1),
        const [
          '!@# first',
          '!@# \tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 8, 1, 5),
      );
    });

    test('multiple modes on multiple lines', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(4, 4, 3, 1),
        const [
          'first',
          '\tsecond line',
          '!@# third line',
          '!@# fourth line',
          'fifth',
        ],
        const Selection(4, 8, 3, 5),
      );
    });

    test('toggle single line', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
        const [
          '!@# first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 5, 1, 5),
      );

      testLineCommentCommand(
        const [
          '!@# first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 4, 1, 4),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
      );
    });

    test('toggle multiple lines', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 4, 1, 1),
        const [
          '!@# first',
          '!@# \tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 8, 1, 5),
      );

      testLineCommentCommand(
        const [
          '!@# first',
          '!@# \tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 7, 1, 4),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 3, 1, 1),
      );
    });

    test('issue #5964: Ctrl+/ to create comment when cursor is at the beginning of the line puts the cursor in a strange position', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
        const [
          '!@# first',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 5, 1, 5),
      );
    });

    test(
      'issue #35673: Comment hotkeys throws the cursor before the comment',
      () {
        testLineCommentCommand(
          const [
            'first',
            '',
            '\tsecond line',
            'third line',
            'fourth line',
            'fifth',
          ],
          const Selection(2, 1, 2, 1),
          const [
            'first',
            '!@# ',
            '\tsecond line',
            'third line',
            'fourth line',
            'fifth',
          ],
          const Selection(2, 5, 2, 5),
        );

        testLineCommentCommand(
          const [
            'first',
            '\t',
            '\tsecond line',
            'third line',
            'fourth line',
            'fifth',
          ],
          const Selection(2, 2, 2, 2),
          const [
            'first',
            '\t!@# ',
            '\tsecond line',
            'third line',
            'fourth line',
            'fifth',
          ],
          const Selection(2, 6, 2, 6),
        );
      },
    );

    test('issue #2837 "Add Line Comment" fault when blank lines involved', () {
      testAddLineCommentCommand(
        const [
          '    if displayName == "":',
          '        displayName = groupName',
          '    description = getAttr(attributes, "description")',
          '    mailAddress = getAttr(attributes, "mail")',
          '',
          '    print "||Group name|%s|" % displayName',
          '    print "||Description|%s|" % description',
          '    print "||Email address|[mailto:%s]|" % mailAddress`',
        ],
        const Selection(1, 1, 8, 56),
        const [
          '    !@# if displayName == "":',
          '    !@#     displayName = groupName',
          '    !@# description = getAttr(attributes, "description")',
          '    !@# mailAddress = getAttr(attributes, "mail")',
          '',
          '    !@# print "||Group name|%s|" % displayName',
          '    !@# print "||Description|%s|" % description',
          '    !@# print "||Email address|[mailto:%s]|" % mailAddress`',
        ],
        const Selection(1, 1, 8, 60),
      );
    });

    test('issue #47004: Toggle comments shouldn\'t move cursor', () {
      testAddLineCommentCommand(
        const ['    A line', '    Another line'],
        const Selection(2, 7, 1, 1),
        const ['    !@# A line', '    !@# Another line'],
        const Selection(2, 11, 1, 1),
      );
    });

    test('insertSpace false', () {
      final testLineCommentCommand = _createTestCommandHelper(
        const CommentRule(lineComment: LineCommentConfig(comment: '!@#')),
        insertSpace: false,
      );

      testLineCommentCommand(
        const ['some text'],
        const Selection(1, 1, 1, 1),
        const ['!@#some text'],
        const Selection(1, 4, 1, 4),
      );
    });

    test('insertSpace false does not remove space', () {
      final testLineCommentCommand = _createTestCommandHelper(
        const CommentRule(lineComment: LineCommentConfig(comment: '!@#')),
        insertSpace: false,
      );

      testLineCommentCommand(
        const ['!@#    some text'],
        const Selection(1, 1, 1, 1),
        const ['    some text'],
        const Selection(1, 1, 1, 1),
      );
    });

    test(
      '#352537: comment token ending with a space does not get a second space',
      () {
        final testLineCommentCommand = _createTestCommandHelper(
          const CommentRule(lineComment: LineCommentConfig(comment: '@REM ')),
        );

        testLineCommentCommand(
          const ['echo hello'],
          const Selection(1, 1, 1, 1),
          const ['@REM echo hello'],
          const Selection(1, 6, 1, 6),
        );

        testLineCommentCommand(
          const ['@REM echo hello'],
          const Selection(1, 6, 1, 6),
          const ['echo hello'],
          const Selection(1, 1, 1, 1),
        );

        testLineCommentCommand(
          const ['echo first', '    echo second'],
          const Selection(1, 1, 2, 16),
          const ['@REM echo first', '@REM     echo second'],
          const Selection(1, 6, 2, 21),
        );

        testLineCommentCommand(
          const ['@REM echo first', '@REM     echo second'],
          const Selection(1, 1, 2, 21),
          const ['echo first', '    echo second'],
          const Selection(1, 1, 2, 16),
        );
      },
    );
  });

  group('ignoreEmptyLines false', () {
    final testLineCommentCommand = _createTestCommandHelper(
      const CommentRule(
        lineComment: LineCommentConfig(comment: '!@#'),
        blockComment: (open: '<!@#', close: '#@!>'),
      ),
      ignoreEmptyLines: false,
    );

    test('does not ignore whitespace lines', () {
      testLineCommentCommand(
        const ['\tsome text', '\t   ', '', '\tsome more text'],
        const Selection(4, 2, 1, 1),
        const ['!@# \tsome text', '!@# \t   ', '!@# ', '!@# \tsome more text'],
        const Selection(4, 6, 1, 5),
      );
    });

    test('removes its own', () {
      testLineCommentCommand(
        const ['\t!@# some text', '\t   ', '\t\t!@# some more text'],
        const Selection(3, 2, 1, 1),
        const ['\tsome text', '\t   ', '\t\tsome more text'],
        const Selection(3, 2, 1, 1),
      );
    });

    test('works in only whitespace', () {
      testLineCommentCommand(
        const ['\t    ', '\t', '\t\tsome more text'],
        const Selection(3, 1, 1, 1),
        const ['\t!@#     ', '\t!@# ', '\t\tsome more text'],
        const Selection(3, 1, 1, 1),
      );
    });

    test('comments single line', () {
      testLineCommentCommand(
        const ['some text', '\tsome more text'],
        const Selection(1, 1, 1, 1),
        const ['!@# some text', '\tsome more text'],
        const Selection(1, 5, 1, 5),
      );
    });

    test('detects indentation', () {
      testLineCommentCommand(
        const ['\tsome text', '\tsome more text'],
        const Selection(2, 2, 1, 1),
        const ['\t!@# some text', '\t!@# some more text'],
        const Selection(2, 2, 1, 1),
      );
    });
  });

  group('Editor Contrib - Line Comment As Block Comment', () {
    final testLineCommentCommand = _createTestCommandHelper(
      const CommentRule(
        lineComment: LineCommentConfig(comment: ''),
        blockComment: (open: '(', close: ')'),
      ),
    );

    test('fall back to block comment command', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
        const [
          '( first )',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 3, 1, 3),
      );
    });

    test('fall back to block comment command - toggle', () {
      testLineCommentCommand(
        const [
          '(first)',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 7, 1, 2),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 6, 1, 1),
      );
    });

    test('bug 9513 - expand single line to uncomment auto block', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 1),
        const [
          '( first )',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 3, 1, 3),
      );
    });

    test('bug 9691 - always expand selection to line boundaries', () {
      testLineCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(3, 2, 1, 3),
        const [
          '( first',
          '\tsecond line',
          'third line )',
          'fourth line',
          'fifth',
        ],
        const Selection(3, 2, 1, 5),
      );

      testLineCommentCommand(
        const [
          '(first',
          '\tsecond line',
          'third line)',
          'fourth line',
          'fifth',
        ],
        const Selection(3, 11, 1, 2),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(3, 11, 1, 1),
      );
    });
  });

  group('Editor Contrib - Line Comment As Block Comment 2', () {
    final testLineCommentCommand = _createTestCommandHelper(
      const CommentRule(blockComment: (open: '<!@#', close: '#@!>')),
    );

    test('no selection => uses indentation', () {
      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(1, 1, 1, 1),
        const [
          '\t\t<!@# first\t     #@!>',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(1, 1, 1, 1),
      );

      testLineCommentCommand(
        const [
          '\t\t<!@#first\t    #@!>',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(1, 1, 1, 1),
        const [
          '\t\tfirst\t   ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(1, 1, 1, 1),
      );
    });

    test('can remove', () {
      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 1, 5, 1),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 1, 5, 1),
      );

      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 3, 5, 3),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 3, 5, 3),
      );

      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 4, 5, 4),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 3, 5, 3),
      );

      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 16, 5, 3),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 8, 5, 3),
      );

      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 12, 5, 7),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 8, 5, 3),
      );

      testLineCommentCommand(
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        const Selection(5, 18, 5, 18),
        const [
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
        const Selection(5, 10, 5, 10),
      );
    });

    test('issue #993: Remove comment does not work consistently in HTML', () {
      testLineCommentCommand(
        const ['     asd qwe', '     asd qwe', ''],
        const Selection(1, 1, 3, 1),
        const ['     <!@# asd qwe', '     asd qwe #@!>', ''],
        const Selection(1, 1, 3, 1),
      );

      testLineCommentCommand(
        const ['     <!@#asd qwe', '     asd qwe#@!>', ''],
        const Selection(1, 1, 3, 1),
        const ['     asd qwe', '     asd qwe', ''],
        const Selection(1, 1, 3, 1),
      );
    });
  });

  group('Editor Contrib - Line Comment in mixed modes', () {
    /// The text is in one language, and a line that begins with two spaces in another
    /// one.
    void testLineCommentCommand(
      List<String> lines,
      Selection selection,
      List<String> expectedLines,
      Selection expectedSelection,
    ) {
      final registration = tokenizationRegistry.register(
        kPlaintextLanguageId,
        TestTokenizationSupport(
          (line, state) => (
            tokens: [
              0,
              (line.startsWith('  ')
                      ? LanguageId.nullLanguage
                      : LanguageId.plainText)
                  .value,
            ],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      withTestCodeEditor(
        lines.join('\n'),
        configuration: const LanguageConfiguration(
          comments: CommentRule(
            lineComment: LineCommentConfig(comment: '//'),
            blockComment: (open: '/*', close: '*/'),
          ),
        ),
        (editor) {
          final inner = editor.configurations.register(
            TestLanguageIdCodec().decodeLanguageId(.nullLanguage),
            const LanguageConfiguration(
              comments: CommentRule(blockComment: (open: '{/*', close: '*/}')),
            ),
          );
          addTearDown(inner.dispose);
          editor.model.tokenization.forceTokenization(editor.model.lineCount);
          editor
            ..selections = [selection]
            ..executeCommands('tests', [
              _LineComments(
                editor.configurations,
                selection,
                action: .toggle,
                insertSpace: true,
                ignoreEmptyLines: true,
              ),
            ]);
          expect(editor.model.getLinesContent(), expectedLines);
          expect(editor.selection, expectedSelection);
        },
      );
    }

    test('issue #24047 (part 1): Commenting code in JSX files', () {
      testLineCommentCommand(
        const [
          'import React from \'react\';',
          'const Loader = () => (',
          '  <div>',
          '    Loading...',
          '  </div>',
          ');',
          'export default Loader;',
        ],
        const Selection(1, 1, 7, 22),
        const [
          '// import React from \'react\';',
          '// const Loader = () => (',
          '//   <div>',
          '//     Loading...',
          '//   </div>',
          '// );',
          '// export default Loader;',
        ],
        const Selection(1, 4, 7, 25),
      );
    });

    test('issue #24047 (part 2): Commenting code in JSX files', () {
      testLineCommentCommand(
        const [
          'import React from \'react\';',
          'const Loader = () => (',
          '  <div>',
          '    Loading...',
          '  </div>',
          ');',
          'export default Loader;',
        ],
        const Selection(3, 4, 3, 4),
        const [
          'import React from \'react\';',
          'const Loader = () => (',
          '  {/* <div> */}',
          '    Loading...',
          '  </div>',
          ');',
          'export default Loader;',
        ],
        const Selection(3, 8, 3, 8),
      );
    });

    test('issue #36173: Commenting code in JSX tag body', () {
      testLineCommentCommand(
        const ['<div>', '  {123}', '</div>'],
        const Selection(2, 4, 2, 4),
        const ['<div>', '  {/* {123} */}', '</div>'],
        const Selection(2, 8, 2, 8),
      );
    });
  });
}
