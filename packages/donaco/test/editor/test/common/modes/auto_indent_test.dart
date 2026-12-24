import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages/auto_indent.dart';
import 'package:donaco/src/editor/common/languages/enter_action.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/indent_rules.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';
import 'supports/indentation_rules.dart';
import 'test_language_configuration_service.dart';

const _kLanguageId = 'indented';

const _kConverter = IndentConverter(
  tabSize: 4,
  indentSize: 2,
  insertSpaces: true,
);

void main() {
  late TestLanguageConfigurationService configurations;
  late AutoIndent autoIndent;

  setUp(() {
    configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    configurations.register(
      _kLanguageId,
      LanguageConfiguration(
        brackets: const [(open: '{', close: '}'), (open: '(', close: ')')],
        autoClosingPairs: const [
          AutoClosingPairConditional(open: '{', close: '}'),
        ],
        indentationRules: javascriptIndentationRules,
        onEnterRules: [
          OnEnterRule(
            beforeText: RegExp(r'^\s*/\*\*$'),
            action: const EnterAction(indentAction: .none, appendText: ' * '),
          ),
          OnEnterRule(
            beforeText: RegExp(r'^\s*(\*/|end)$'),
            action: const EnterAction(indentAction: .none, removeText: 1),
          ),
          OnEnterRule(
            beforeText: RegExp(r'^\s*<\w>$'),
            afterText: RegExp('^</'),
            action: const EnterAction(indentAction: .indentOutdent),
          ),
          OnEnterRule(
            beforeText: RegExp(r'^\s*<\w>$'),
            action: const EnterAction(indentAction: .indent, appendText: '+'),
          ),
        ],
      ),
    );
    autoIndent = AutoIndent(.full, configurations);
  });

  TextModel createModel(List<String> lines) {
    final model = createTextModel(lines.join('\n'), languageId: _kLanguageId);
    addTearDown(model.dispose);
    return model;
  }

  group('IndentConverter', () {
    test('goes to the next stop and to the one before', () {
      for (final (insertSpaces, indentation, more, less) in [
        (true, '', '  ', ''),
        (true, '   ', '    ', '  '),
        (true, '\t', '      ', '  '),
        (false, '', '\t', ''),
        (false, '     ', '\t\t', '\t'),
        (false, '\t', '\t\t', ''),
      ]) {
        final converter = IndentConverter(
          tabSize: 4,
          indentSize: 2,
          insertSpaces: insertSpaces,
        );
        expect(converter.shiftIndent(indentation), more);
        expect(converter.unshiftIndent(indentation), less);
      }
    });

    test('looks only at what is before the column', () {
      expect(_kConverter.shiftIndentBefore('    x', 3), '    ');
      expect(_kConverter.unshiftIndentBefore('    x', 4), '  ');
    });
  });

  group('the inherited indentation', () {
    void check(
      List<String> lines,
      InheritedIndent? expected, {
      bool honors = true,
    }) {
      final result = autoIndent.getInheritIndentForLine(
        TextVirtualModel(createModel(lines)),
        lines.length,
        honorIntentionalIndent: honors,
      );
      expect(
        (result?.indentation, result?.indents, result?.lineNumber),
        (expected?.indentation, expected?.indents, expected?.lineNumber),
        reason: '$lines',
      );
    }

    test('is empty for the first line with text', () {
      check([''], const .new(''));
      check(['', '', ''], const .new(''));
    });

    test('is that of the line before', () {
      check(['  a', ''], const .new('  ', lineNumber: 1));
      check(['  {', ''], const .new('  ', indents: true, lineNumber: 1));
      check(['{', '  }', ''], const .new('  ', lineNumber: 2));
    });

    test('goes past lines that do not count', () {
      check([
        '  {',
        '',
        '   ',
        '',
      ], const .new('  ', indents: true, lineNumber: 1));
      check(['  a', '    * text', ''], const .new('  ', lineNumber: 1));
    });

    test('a line without a bracket indents only the next one', () {
      check(['if (a)', ''], const .new('', indents: true, lineNumber: 1));
      check(['if (a)', '  b', ''], const .new('', lineNumber: 1));
      check(['if (a)', '  if (b)', '    c', ''], const .new('', lineNumber: 1));
    });

    test('is that of the code if the user has changed it', () {
      const lines = ['{', '  a', '      b', ''];
      check(lines, const .new('      ', lineNumber: 3));
      check(lines, const .new('', indents: true, lineNumber: 1), honors: false);
      check(
        ['a', '  b', '    c', ''],
        const .new('', lineNumber: 1),
        honors: false,
      );
    });

    test('is not known without rules', () {
      final model = TextVirtualModel(createModel(['{', '']));
      for (final strategy in EditorAutoIndentStrategy.values) {
        expect(
          AutoIndent(
            strategy,
            configurations,
          ).getInheritIndentForLine(model, 2),
          strategy >= .full ? isNotNull : isNull,
        );
      }
      final plain = createTextModel('{\n');
      addTearDown(plain.dispose);
      expect(
        autoIndent.getInheritIndentForLine(TextVirtualModel(plain), 2),
        isNull,
      );
    });
  });

  test('the good indentation of a line', () {
    for (final (lines, expected) in [
      (['{', 'a'], '  '),
      (['  {', '}'], '  '),
      (['  a', '}'], ''),
      (['  a', 'b'], '  '),
      // The rules for Enter come first.
      (['  /**', 'a'], '   '),
      (['   end', 'a'], '  '),
      (['  <a>', '', '<b>', 'a'], '  '),
      (['<a>', 'a'], '  '),
      (['  <a>', '}'], '  '),
      // They count only for the line below.
      (['  /**', '', 'a'], '  '),
    ]) {
      expect(
        autoIndent.getGoodIndentForLine(
          TextVirtualModel(createModel(lines)),
          _kLanguageId,
          lines.length,
          _kConverter,
        ),
        expected,
        reason: '$lines',
      );
    }
  });

  test('the indentation around an Enter', () {
    for (final (lines, range, expected) in [
      (
        ['  {}'],
        const Range(1, 4, 1, 4),
        (beforeEnter: '  ', afterEnter: '  '),
      ),
      (
        ['  {a'],
        const Range(1, 4, 1, 4),
        (beforeEnter: '  ', afterEnter: '    '),
      ),
      (['  a }'], const Range(1, 4, 1, 4), (beforeEnter: '  ', afterEnter: '')),
      (
        ['  {', 'a }'],
        const Range(1, 4, 2, 2),
        (beforeEnter: '  ', afterEnter: '  '),
      ),
      // The bracket is deleted.
      (
        ['  {a'],
        const Range(1, 3, 1, 4),
        (beforeEnter: '  ', afterEnter: '  '),
      ),
      (
        ['    a'],
        const Range(1, 3, 1, 3),
        (beforeEnter: '  ', afterEnter: '  '),
      ),
    ]) {
      expect(
        autoIndent.getIndentForEnter(createModel(lines), range, _kConverter),
        expected,
        reason: '$lines $range',
      );
    }
  });

  test('typing a character can change the indentation', () {
    final pairs = configurations
        .getLanguageConfiguration(_kLanguageId)
        .autoClosingPairs;
    for (final (lines, character, expected) in [
      (['  {', '    '], '}', '  '),
      (['  a', '  '], '}', ''),
      // The line already begins with one.
      (['  {', '    }'], '}', null),
      (['  {', '    '], 'a', null),
      // A block below a condition is not indented.
      (['if (a)', '  '], '{', ''),
      // The user has chosen another indentation.
      (['if (a)', '    '], '{', null),
      (['if (a)', '  b'], '{', null),
      // Not a bracket that the editor closes.
      (['if (a)', '  '], '(', null),
      (['a', '  '], '{', null),
      (['  '], '{', null),
    ]) {
      final column = lines.last.length + 1;
      expect(
        autoIndent.getIndentActionForType(
          createModel(lines),
          Range(lines.length, column, lines.length, column),
          character,
          _kConverter,
          pairs,
        ),
        expected,
        reason: '$lines $character',
      );
    }
  });

  test('typing over a selection keeps the indentation', () {
    expect(
      autoIndent.getIndentActionForType(
        createModel(['if (a)', '  ']),
        const Range(2, 1, 2, 3),
        '{',
        _kConverter,
        configurations.getLanguageConfiguration(_kLanguageId).autoClosingPairs,
      ),
      isNull,
    );
  });

  test('what the rules say about a line', () {
    final model = createModel(['{', '}', 'if (a)', ' * b', 'c']);
    expect(
      [for (var i = 0; i <= 6; i++) autoIndent.getIndentMetadata(model, i)],
      <IndentMetadata?>[
        null,
        .increase,
        .decrease,
        .indentNextLine,
        .unindent,
        IndentMetadata.none,
        null,
      ],
    );
  });

  group('getEnterAction', () {
    (IndentAction, String, int, String)? run(List<String> lines, int column) {
      final action = getEnterAction(
        .full,
        createModel(lines),
        Range(lines.length, column, lines.length, column),
        configurations,
      );
      return action == null
          ? null
          : (
              action.indentAction,
              action.appendText,
              action.removeText,
              action.indentation,
            );
    }

    test('follows the rules of the language', () {
      expect(run(['  /**'], 6), (IndentAction.none, ' * ', 0, '  '));
      expect(run(['   */'], 6), (IndentAction.none, '', 1, '  '));
      expect(run(['a'], 2), null);
    });

    test('puts a tab before the text of a line that is indented', () {
      expect(run([' <a>'], 5), (IndentAction.indent, '\t+', 0, ' '));
      expect(run([' <a></a>'], 5), (IndentAction.indentOutdent, '\t', 0, ' '));
      expect(run(['{}'], 2), (IndentAction.indentOutdent, '\t', 0, ''));
    });

    test('has no more indentation than there is before the cursor', () {
      expect(run(['    {'], 3), null);
      expect(run(['  {'], 4), (IndentAction.indent, '\t', 0, '  '));
    });
  });
}
