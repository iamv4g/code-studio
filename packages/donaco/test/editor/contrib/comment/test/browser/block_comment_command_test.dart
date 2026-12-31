// Upstream: src/vs/editor/contrib/comment/test/browser/blockCommentCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/comment/browser/block_comment_command.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_command.dart';

void _testCommentCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection, {
  bool insertSpace = true,
}) => testCommand(
  lines,
  selection,
  (configurations, selection) =>
      BlockCommentCommand(selection, configurations, insertSpace: insertSpace),
  expectedLines,
  expectedSelection,
  configuration: const LanguageConfiguration(
    comments: CommentRule(
      lineComment: LineCommentConfig(comment: '!@#'),
      blockComment: (open: '<0', close: '0>'),
    ),
  ),
);

void main() {
  group('Editor Contrib - Block Comment Command', () {
    test('empty selection wraps itself', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 3),
        const [
          'fi<0  0>rst',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 6, 1, 6),
      );
    });

    test('invisible selection ignored', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 1, 1, 1),
        const [
          '<0 first',
          ' 0>\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 4, 2, 1),
      );
    });

    test('bug9511', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 6, 1, 1),
        const [
          '<0 first 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 4, 1, 9),
      );

      _testCommentCommand(
        const [
          '<0first0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 8, 1, 3),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 6),
      );
    });

    test('one line selection', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 6, 1, 3),
        const [
          'fi<0 rst 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 6, 1, 9),
      );
    });

    test('one line selection toggle', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 6, 1, 3),
        const [
          'fi<0 rst 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 6, 1, 9),
      );

      _testCommentCommand(
        const [
          'fi<0rst0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 8, 1, 5),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 6),
      );

      _testCommentCommand(
        const [
          '<0 first 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 10, 1, 1),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 6),
      );

      _testCommentCommand(
        const [
          '<0 first0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 9, 1, 1),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 6),
      );

      _testCommentCommand(
        const [
          '<0first 0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 9, 1, 1),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 1, 6),
      );

      _testCommentCommand(
        const [
          'fi<0rst0>',
          '\tsecond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 8, 1, 5),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 6),
      );
    });

    test('multi line selection', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 4, 1, 1),
        const [
          '<0 first',
          '\tse 0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 4, 2, 4),
      );
    });

    test('multi line selection toggle', () {
      _testCommentCommand(
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(2, 4, 1, 1),
        const [
          '<0 first',
          '\tse 0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 4, 2, 4),
      );

      _testCommentCommand(
        const [
          '<0first',
          '\tse0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 4, 1, 3),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 2, 4),
      );

      _testCommentCommand(
        const [
          '<0 first',
          '\tse0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 4, 1, 3),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 2, 4),
      );

      _testCommentCommand(
        const [
          '<0first',
          '\tse 0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 4, 1, 3),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 2, 4),
      );

      _testCommentCommand(
        const [
          '<0 first',
          '\tse 0>cond line',
          'third line',
          'fourth line',
          'fifth',
        ],
        const Selection(2, 4, 1, 3),
        const ['first', '\tsecond line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 2, 4),
      );
    });

    test('fuzzy removes', () {
      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 5, 1, 7),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );

      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 5, 1, 6),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );

      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 5, 1, 5),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );

      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 5, 1, 11),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );

      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 1, 1, 11),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );

      _testCommentCommand(
        const ['asd <0 qwe', 'asd 0> qwe'],
        const Selection(2, 7, 1, 11),
        const ['asd qwe', 'asd qwe'],
        const Selection(1, 5, 2, 4),
      );
    });

    test('bug #30358', () {
      _testCommentCommand(
        const ['<0 start 0> middle end'],
        const Selection(1, 20, 1, 23),
        const ['<0 start 0> middle <0 end 0>'],
        const Selection(1, 23, 1, 26),
      );

      _testCommentCommand(
        const ['<0 start 0> middle <0 end 0>'],
        const Selection(1, 13, 1, 19),
        const ['<0 start 0> <0 middle 0> <0 end 0>'],
        const Selection(1, 16, 1, 22),
      );
    });

    test('issue #34618', () {
      _testCommentCommand(
        const ['<0  0> middle end'],
        const Selection(1, 4, 1, 4),
        const [' middle end'],
        const Selection(1, 1, 1, 1),
      );
    });

    test('insertSpace false', () {
      _testCommentCommand(
        const ['some text'],
        const Selection(1, 1, 1, 5),
        const ['<0some0> text'],
        const Selection(1, 3, 1, 7),
        insertSpace: false,
      );
    });

    test('insertSpace false does not remove space', () {
      _testCommentCommand(
        const ['<0 some 0> text'],
        const Selection(1, 4, 1, 8),
        const [' some  text'],
        const Selection(1, 1, 1, 7),
        insertSpace: false,
      );
    });
  });
}
