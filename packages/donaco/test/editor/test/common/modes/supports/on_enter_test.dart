// Upstream: src/vs/editor/test/common/modes/supports/onEnter.test.ts

import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/on_enter.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import 'on_enter_rules.dart';

void main() {
  group('OnEnter', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void Function(String, String, IndentAction) brackets(
      OnEnterSupport support,
    ) => (beforeText, afterText, expected) {
      final actual = support.onEnter(
        .advanced,
        previousLineText: '',
        beforeEnterText: beforeText,
        afterEnterText: afterText,
      );
      if (expected == .none) {
        expect(actual, isNull);
      } else {
        expect(actual!.indentAction, expected);
      }
    };

    void Function(String, String, String, IndentAction?, String?, [int]) rules(
      OnEnterSupport support,
    ) =>
        (
          previousLineText,
          beforeText,
          afterText,
          expectedIndentAction,
          expectedAppendText, [
          removeText = 0,
        ]) {
          final actual = support.onEnter(
            .advanced,
            previousLineText: previousLineText,
            beforeEnterText: beforeText,
            afterEnterText: afterText,
          );
          expect(
            actual?.indentAction,
            expectedIndentAction,
            reason: beforeText,
          );
          if (expectedAppendText != null) {
            expect(actual!.appendText, expectedAppendText, reason: beforeText);
          }
          if (removeText != 0) {
            expect(actual!.removeText, removeText, reason: beforeText);
          }
        };

    test('uses brackets', () {
      final testIndentAction = brackets(
        OnEnterSupport(
          brackets: const [
            (open: '(', close: ')'),
            (open: 'begin', close: 'end'),
          ],
        ),
      );

      testIndentAction('a', '', .none);
      testIndentAction('', 'b', .none);
      testIndentAction('(', 'b', .indent);
      testIndentAction('a', ')', .none);
      testIndentAction('begin', 'ending', .indent);
      testIndentAction('abegin', 'end', .none);
      testIndentAction('begin', ')', .indent);
      testIndentAction('begin', 'end', .indentOutdent);
      testIndentAction('begin ', ' end', .indentOutdent);
      testIndentAction(' begin', 'end//as', .indentOutdent);
      testIndentAction('(', ')', .indentOutdent);
      testIndentAction('( ', ')', .indentOutdent);
      testIndentAction('a(', ')b', .indentOutdent);
      testIndentAction('(', '', .indent);
      testIndentAction('(', 'foo', .indent);
      testIndentAction('begin', 'foo', .indent);
      testIndentAction('begin', '', .indent);
    });

    test('Issue #121125: onEnterRules with global modifier', () {
      final testIndentAction = rules(
        OnEnterSupport(
          onEnterRules: [
            OnEnterRule(
              action: const EnterAction(
                appendText: '/// ',
                indentAction: .outdent,
              ),
              beforeText: RegExp(r'^\s*\/{3}.*$', multiLine: true),
            ),
          ],
        ),
      );

      testIndentAction('/// line', '/// line', '', .outdent, '/// ');
      testIndentAction('/// line', '/// line', '', .outdent, '/// ');
    });

    test('uses regExpRules', () {
      final testIndentAction = rules(
        OnEnterSupport(onEnterRules: javascriptOnEnterRules),
      );

      testIndentAction('', '\t/**', ' */', .indentOutdent, ' * ');
      testIndentAction('', '\t/**', '', .none, ' * ');
      testIndentAction('', '\t/** * / * / * /', '', .none, ' * ');
      testIndentAction('', '\t/** /*', '', .none, ' * ');
      testIndentAction('', '/**', '', .none, ' * ');
      testIndentAction('', '\t/**/', '', null, null);
      testIndentAction('', '\t/***/', '', null, null);
      testIndentAction('', '\t/*******/', '', null, null);
      testIndentAction('', '\t/** * * * * */', '', null, null);
      testIndentAction('', '\t/** */', '', null, null);
      testIndentAction('', '\t/** asdfg */', '', null, null);
      testIndentAction('', '\t/* asdfg */', '', null, null);
      testIndentAction('', '\t/* asdfg */', '', null, null);
      testIndentAction('', '\t/** asdfg */', '', null, null);
      testIndentAction('', '*/', '', null, null);
      testIndentAction('', '\t/*', '', null, null);
      testIndentAction('', '\t*', '', null, null);
      testIndentAction('\t/**', '\t *', '', .none, '* ');
      testIndentAction('\t * something', '\t *', '', .none, '* ');
      testIndentAction('\t *', '\t *', '', .none, '* ');
      testIndentAction('', '\t */', '', .none, null, 1);
      testIndentAction('', '\t * */', '', .none, null, 1);
      testIndentAction('', '\t * * / * / * / */', '', null, null);
      testIndentAction('\t/**', '\t * ', '', .none, '* ');
      testIndentAction('\t * something', '\t * ', '', .none, '* ');
      testIndentAction('\t *', '\t * ', '', .none, '* ');
      testIndentAction('/**', ' * ', '', .none, '* ');
      testIndentAction(' * something', ' * ', '', .none, '* ');
      testIndentAction(' *', ' * asdfsfagadfg', '', .none, '* ');
      testIndentAction('/**', ' * asdfsfagadfg * * * ', '', .none, '* ');
      testIndentAction(
        ' * something',
        ' * asdfsfagadfg * * * ',
        '',
        .none,
        '* ',
      );
      testIndentAction(' *', ' * asdfsfagadfg * * * ', '', .none, '* ');
      testIndentAction('/**', ' * /*', '', .none, '* ');
      testIndentAction(' * something', ' * /*', '', .none, '* ');
      testIndentAction(' *', ' * /*', '', .none, '* ');
      testIndentAction('/**', ' * asdfsfagadfg * / * / * /', '', .none, '* ');
      testIndentAction(
        ' * something',
        ' * asdfsfagadfg * / * / * /',
        '',
        .none,
        '* ',
      );
      testIndentAction(' *', ' * asdfsfagadfg * / * / * /', '', .none, '* ');
      testIndentAction('/**', ' * asdfsfagadfg * / * / * /*', '', .none, '* ');
      testIndentAction(
        ' * something',
        ' * asdfsfagadfg * / * / * /*',
        '',
        .none,
        '* ',
      );
      testIndentAction(' *', ' * asdfsfagadfg * / * / * /*', '', .none, '* ');
      testIndentAction('', ' */', '', .none, null, 1);
      testIndentAction(' */', ' * test() {', '', .indent, null, 0);
      testIndentAction('', '\t */', '', .none, null, 1);
      testIndentAction('', '\t\t */', '', .none, null, 1);
      testIndentAction('', '   */', '', .none, null, 1);
      testIndentAction('', '     */', '', .none, null, 1);
      testIndentAction('', '\t     */', '', .none, null, 1);
      testIndentAction(
        '',
        ' *--------------------------------------------------------------------------------------------*/',
        '',
        .none,
        null,
        1,
      );
      // issue #43469
      testIndentAction('class A {', '    * test() {', '', .indent, null, 0);
      testIndentAction('', '    * test() {', '', .indent, null, 0);
      testIndentAction('    ', '    * test() {', '', .indent, null, 0);
      testIndentAction('class A {', '  * test() {', '', .indent, null, 0);
      testIndentAction('', '  * test() {', '', .indent, null, 0);
      testIndentAction('  ', '  * test() {', '', .indent, null, 0);
    });

    test('issue #141816', () {
      final testIndentAction = brackets(
        OnEnterSupport(onEnterRules: javascriptOnEnterRules),
      );

      testIndentAction('const r = /{/;', '', .none);
      testIndentAction('const r = /{[0-9]/;', '', .none);
      testIndentAction('const r = /[a-zA-Z]{/;', '', .none);
    });
  });

  group('OnEnter, more', () {
    String? action(
      OnEnterSupport support,
      String before,
      String after, {
      EditorAutoIndentStrategy autoIndent = .full,
      String previous = '',
    }) => support
        .onEnter(
          autoIndent,
          previousLineText: previous,
          beforeEnterText: before,
          afterEnterText: after,
        )
        ?.indentAction
        .name;

    test('has brackets of its own', () {
      expect(OnEnterSupport.defaultBrackets, const [
        (open: '(', close: ')'),
        (open: '{', close: '}'),
        (open: '[', close: ']'),
      ]);
      final support = OnEnterSupport();
      for (final (open, close) in [('(', ')'), ('{', '}'), ('[', ']')]) {
        expect(action(support, 'a$open', '$close b'), 'indentOutdent');
        expect(action(support, 'a$open ', 'b'), 'indent');
        expect(action(support, 'a$close', 'b'), isNull);
      }
      expect(action(support, '(', ']'), 'indent');
    });

    test('the strategy decides what counts', () {
      final support = OnEnterSupport(
        onEnterRules: [
          OnEnterRule(
            beforeText: RegExp('b'),
            action: const EnterAction(indentAction: .outdent),
          ),
        ],
      );
      expect(
        [
          for (final strategy in EditorAutoIndentStrategy.values) ...[
            action(support, 'b', '', autoIndent: strategy),
            action(support, '{', '', autoIndent: strategy),
            action(support, '{', '}', autoIndent: strategy),
          ],
        ],
        [
          null, null, null, //
          null, null, null,
          null, 'indent', 'indentOutdent',
          'outdent', 'indent', 'indentOutdent',
          'outdent', 'indent', 'indentOutdent',
        ],
      );
    });

    test('all three texts of a rule must match', () {
      final support = OnEnterSupport(
        brackets: const [],
        onEnterRules: [
          OnEnterRule(
            beforeText: RegExp('b'),
            afterText: RegExp('a'),
            previousLineText: RegExp('p'),
            action: const EnterAction(indentAction: .indent),
          ),
        ],
      );
      expect(action(support, 'b', 'a', previous: 'p'), 'indent');
      expect(action(support, '-', 'a', previous: 'p'), isNull);
      expect(action(support, 'b', '-', previous: 'p'), isNull);
      expect(action(support, 'b', 'a', previous: '-'), isNull);
    });

    test('an open bracket at the end is a word of its own', () {
      final support = OnEnterSupport(
        brackets: const [(open: 'do', close: 'end'), (open: '{', close: '}')],
      );
      for (final before in ['do', 'a do', '(do \t', 'do\u00a0\ufeff', 'a{ ']) {
        expect(action(support, before, ''), 'indent', reason: before);
      }
      // NEL is no white space for an expression.
      for (final before in [
        ...['undo', '_do', '1do', 'doo', 'do a', 'o', ' ', 'do\u0085'],
      ]) {
        expect(action(support, before, ''), isNull, reason: before);
      }
      expect(action(support, 'do', ' end;'), 'indentOutdent');
      expect(action(support, 'do', 'ends'), 'indent');
    });

    test('brackets without a text', () {
      final support = OnEnterSupport(brackets: const [(open: '', close: '')]);
      expect(action(support, 'a', 'b'), 'indentOutdent');
      expect(action(support, '', 'b'), isNull);
      expect(action(support, 'a', ''), 'indent');
    });
  });
}
