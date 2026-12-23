// Upstream: src/vs/editor/test/common/modes/languageConfiguration.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../modes_test_utils.dart';
import 'test_language_configuration_service.dart';

void main() {
  StandardAutoClosingPairConditional create({
    required String open,
    required String close,
    List<String> notIn = const [],
    RegExp? beforeText,
  }) => StandardAutoClosingPairConditional(
    AutoClosingPairConditional(
      open: open,
      close: close,
      notIn: notIn,
      beforeText: beforeText,
    ),
  );

  group('StandardAutoClosingPairConditional', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('Missing notIn', () {
      final v = create(open: '{', close: '}');
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), true);
    });

    test('Empty notIn', () {
      final v = create(open: '{', close: '}', notIn: []);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), true);
    });

    test('Invalid notIn', () {
      final v = create(open: '{', close: '}', notIn: ['bla']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), true);
    });

    test('notIn in strings', () {
      final v = create(open: '{', close: '}', notIn: ['string']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), false);
      expect(v.isOK(.regEx), true);
    });

    test('notIn in comments', () {
      final v = create(open: '{', close: '}', notIn: ['comment']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), false);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), true);
    });

    test('notIn in regex', () {
      final v = create(open: '{', close: '}', notIn: ['regex']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), false);
    });

    test('notIn in strings nor comments', () {
      final v = create(open: '{', close: '}', notIn: ['string', 'comment']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), false);
      expect(v.isOK(.string), false);
      expect(v.isOK(.regEx), true);
    });

    test('notIn in strings nor regex', () {
      final v = create(open: '{', close: '}', notIn: ['string', 'regex']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), true);
      expect(v.isOK(.string), false);
      expect(v.isOK(.regEx), false);
    });

    test('notIn in comments nor regex', () {
      final v = create(open: '{', close: '}', notIn: ['comment', 'regex']);
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), false);
      expect(v.isOK(.string), true);
      expect(v.isOK(.regEx), false);
    });

    test('notIn in strings, comments nor regex', () {
      final v = create(
        open: '{',
        close: '}',
        notIn: ['string', 'comment', 'regex'],
      );
      expect(v.isOK(.other), true);
      expect(v.isOK(.comment), false);
      expect(v.isOK(.string), false);
      expect(v.isOK(.regEx), false);
    });

    test('language configurations priorities', () {
      final service = TestLanguageConfigurationService();
      const id = 'testLang1';
      IDisposable register(String comment, int priority) => service.register(
        id,
        LanguageConfiguration(
          comments: CommentRule(lineComment: .new(comment: comment)),
        ),
        priority: priority,
      );
      final d1 = register('1', 100);
      final d2 = register('2', 10);
      expect(
        service.getLanguageConfiguration(id).comments?.lineCommentToken,
        '1',
      );
      d1.dispose();
      d2.dispose();
      service.dispose();
    });
  });

  group('StandardAutoClosingPairConditional, more', () {
    test('shouldAutoCloseBefore', () {
      expect(create(open: '{', close: '}').shouldAutoCloseBefore('a'), isTrue);
      final pair = create(open: '{', close: '}', beforeText: RegExp(r'^\s*$'));
      expect(pair.shouldAutoCloseBefore('  '), isTrue);
      expect(pair.shouldAutoCloseBefore(' a'), isFalse);
    });

    test('neutralCharacter is not in the pair', () {
      const digits = '0123456789';
      const lower = 'abcdefghijklmnopqrstuvwxyz';
      const upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
      String? neutral(String open, String close) =>
          create(open: open, close: close).neutralCharacter;

      expect(neutral('{', '}'), '0');
      expect(neutral('0', '12'), '3');
      expect(neutral('012345678', ''), '9');
      expect(neutral(digits, ''), 'a');
      expect(neutral('', digits), 'a');
      expect(neutral(digits, lower.substring(0, 25)), 'z');
      expect(neutral(digits, lower), 'A');
      expect(neutral(digits + lower, upper.substring(0, 25)), 'Z');
      expect(neutral(digits + lower, upper), isNull);
    });

    test('shouldAutoClose looks at the token before the column', () {
      final pair = create(open: '{', close: '}', notIn: ['string']);
      final line = createFakeScopedLineTokens([
        (text: 'ab', type: .other),
        (text: 'cd', type: .string),
      ]);
      expect(
        [for (var i = 1; i < 6; i++) pair.shouldAutoClose(line, i)],
        [true, true, true, false, false],
      );
    });
  });

  test('what a configuration leaves out is off', () {
    expect(const LineCommentConfig(comment: '//').noIndent, isFalse);
    expect(const FoldingRules().offSide, isFalse);
  });

  test('AutoClosingPairs finds the pairs by both ends', () {
    final ab = create(open: 'ab', close: 'cd');
    final a = create(open: 'a', close: 'd');
    final empty = create(open: 'a', close: '');
    final pairs = AutoClosingPairs([ab, a, empty]);

    expect(pairs.autoClosingPairsOpenByStart, {
      'a': [ab, a, empty],
    });
    expect(pairs.autoClosingPairsOpenByEnd, {
      'b': [ab],
      'a': [a, empty],
    });
    expect(pairs.autoClosingPairsCloseByStart, {
      'c': [ab],
      'd': [a],
      '': [empty],
    });
    expect(pairs.autoClosingPairsCloseByEnd, {
      'd': [ab, a],
      '': [empty],
    });
    expect(pairs.autoClosingPairsCloseSingleChar, {
      'd': [a],
    });
  });
}
