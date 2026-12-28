import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../modes/supports/indentation_rules.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_font_info.dart';
import '../test_text_model.dart';

final _language = LanguageConfiguration(
  comments: const CommentRule(blockComment: (open: '/*', close: '*/')),
  brackets: const [
    (open: '{', close: '}'),
    (open: '(', close: ')'),
    (open: 'begin', close: 'end'),
  ],
  autoClosingPairs: [
    const AutoClosingPairConditional(open: '{', close: '}'),
    const AutoClosingPairConditional(open: '(', close: ')'),
    const AutoClosingPairConditional(open: '"', close: '"'),
    const AutoClosingPairConditional(open: "'", close: "'"),
    const AutoClosingPairConditional(open: '/*', close: ' */'),
    const AutoClosingPairConditional(open: '(*', close: '*)'),
    const AutoClosingPairConditional(open: 'begin', close: 'end'),
    AutoClosingPairConditional(
      open: '<',
      close: '>',
      beforeText: RegExp(r'^\w<$'),
    ),
  ],
  surroundingPairs: const [
    AutoClosingPair(open: '(', close: ')'),
    AutoClosingPair(open: '"', close: '"'),
    AutoClosingPair(open: "'", close: "'"),
  ],
  indentationRules: javascriptIndentationRules,
  onEnterRules: [
    OnEnterRule(
      beforeText: RegExp(r'^\s*/\*\*$'),
      afterText: RegExp(r'^\s*\*/$'),
      action: const EnterAction(
        indentAction: .indentOutdent,
        appendText: ' * ',
      ),
    ),
    OnEnterRule(
      beforeText: RegExp(r'^\s*\*'),
      action: const EnterAction(indentAction: .none, appendText: '* '),
    ),
    OnEnterRule(
      beforeText: RegExp(r'^\s*return\b'),
      action: const EnterAction(indentAction: .outdent, appendText: '~'),
    ),
    OnEnterRule(
      beforeText: RegExp(r':$'),
      action: const EnterAction(indentAction: .indent, appendText: '+'),
    ),
  ],
);

/// Runs operations as the controller of the cursors.
///
/// In the texts `|` is a cursor, and `‹` and `›` enclose a selection, whose
/// cursor is at the end.
class _Editor {
  new(
    String marked, {
    Map<String, Object?> options = const {},
    LanguageConfiguration? language,
    int? indentSize,
    bool insertSpaces = true,
  }) {
    final configurations = TestLanguageConfigurationService();
    configurations.register(kPlaintextLanguageId, language ?? _language);
    model = createTextModel(
      marked.replaceAll(RegExp('[|‹›]'), ''),
      languageConfigurationService: configurations,
      indentSize: indentSize == null ? null : .new(indentSize),
      insertSpaces: insertSpaces,
    );
    addTearDown(model.dispose);
    addTearDown(configurations.dispose);
    operations = TypeOperations(
      CursorConfiguration(
        kPlaintextLanguageId,
        model.options,
        EditorOptions.fromJson(options).validate().compute(
          EnvironmentalOptions(
            outerWidth: 100,
            outerHeight: 100,
            fontInfo: createTestFontInfo(),
            emptySelectionClipboard: true,
          ),
        ),
        configurations,
      ),
      model,
    );

    var offset = 0;
    late Position start;
    for (final character in marked.split('')) {
      final position = model.getPositionAt(offset);
      switch (character) {
        case '|':
          selections.add(.fromPositions(position));
        case '‹':
          start = position;
        case '›':
          selections.add(.fromPositions(start, position));
        default:
          offset++;
      }
    }
  }

  late final TextModel model;
  late final TypeOperations operations;
  List<Selection> selections = [];
  EditOperationType type = .other;
  EditOperationResult? last;
  final _closed = <String>[];

  EnterOperation get enter => EnterOperation(operations.config, model);

  List<Range> get autoClosedCharacters => [
    for (final id in _closed)
      if (model.getTrackedRange(id) case final range? when !range.isEmpty)
        range,
  ];

  /// The text with its marks.
  String get marked {
    final marks = <(int, int, String)>[];
    for (final selection in selections) {
      final start = model.getOffsetAt(selection.startPosition);
      final end = model.getOffsetAt(selection.endPosition);
      marks.addAll(
        start == end ? [(start, 1, '|')] : [(start, 2, '‹'), (end, 0, '›')],
      );
    }
    // From the end, so that the offsets stay right.
    marks.sort((a, b) => b.$1 != a.$1 ? b.$1 - a.$1 : b.$2 - a.$2);
    var text = model.getValue();
    for (final (offset, _, mark) in marks) {
      text = text.replaceRange(offset, offset, mark);
    }
    return text;
  }

  void press(String keys) {
    for (final key in keys.split('')) {
      model.tokenization.forceTokenization(model.lineCount);
      execute(operations.type(type, selections, autoClosedCharacters, key));
    }
  }

  void run(List<ICommand> commands) => execute(
    EditOperationResult(
      .other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    ),
  );

  void execute(EditOperationResult? result) {
    last = result;
    if (result == null) return;
    if (result.shouldPushStackElementBefore) model.pushStackElement();
    selections =
        executeCommands(model, selections, result.commands) ?? selections;
    if (result.shouldPushStackElementAfter) model.pushStackElement();
    type = result.type;
    for (final command in result.commands) {
      if (command case TypeWithAutoClosingCommand(:final pair?)) {
        _closed.add(
          model.setTrackedRange(
            null,
            pair.closeCharacter,
            .neverGrowsWhenTypingAtEdges,
          )!,
        );
      }
    }
    if (result.followUp case final followUp?) {
      execute(followUp(selections));
    }
  }

  /// The texts to which each step of undo goes back.
  List<String> undoAll() {
    final result = <String>[];
    while (model.canUndo) {
      model.undo();
      result.add(model.getValue());
    }
    return result;
  }
}

/// Types [keys] in the text [before].
void _check(
  String before,
  String keys,
  String after, {
  Map<String, Object?> options = const {},
  LanguageConfiguration? language,
  int? indentSize,
  bool insertSpaces = true,
}) {
  final editor = _Editor(
    before,
    options: options,
    language: language,
    indentSize: indentSize,
    insertSpaces: insertSpaces,
  )..press(keys);
  expect(editor.marked, after, reason: '$before + $keys, $options');
}

void main() {
  tearDown(() => globalInputMode.mode = .insert);

  group('typing', () {
    test('replaces the selections, or the text behind in overtype mode', () {
      _check('a|b‹cd›', 'x', 'ax|bx|');
      globalInputMode.mode = .overtype;
      _check('a|bc', 'xy', 'axy|');
      _check('a|', 'x', 'ax|');
    });

    test('has an undo stop before a space that follows a word', () {
      for (final (keys, undone) in [
        ('ab', ['']),
        ('ab cd', ['ab', '']),
        ('ab  cd', ['ab  ', 'ab', '']),
        ('ab  ', ['ab', '']),
        // Only the first space of a word keeps it in the step.
        (' ab', ['']),
      ]) {
        final editor = _Editor('|')..press(keys);
        expect(editor.undoAll(), undone, reason: '"$keys"');
      }
    });

    test('of a text without the help of the editor', () {
      final editor = _Editor('a|b‹c›');
      editor.execute(
        editor.operations.typeWithoutInterceptors(
          .other,
          editor.selections,
          '(',
        ),
      );
      expect(editor.marked, 'a(|b(|');
      expect(editor.last!.shouldPushStackElementAfter, isFalse);
    });
  });

  group('a pair', () {
    test('is closed before white space, a closing character and the end', () {
      _check('|', '(', '(|)');
      _check('| a', '(', '(|) a');
      _check('{|}', '(', '{(|)}');
      _check('|a', '(', '(|a');
      _check('|(', '(', '(|(');
      const options = {'autoClosingBrackets': 'beforeWhitespace'};
      _check('{|}', '(', '{(|)}', options: options);
      // A quote both opens and closes, so it is no closing character.
      _check('|"', '(', '(|"', options: options);
      // All cursors have to agree.
      _check('|\n|', '(', '(|)\n(|)');
      _check('|\n|a', '(', '(|\n(|a');
      _check('|\n‹a›', '(', '(|\n(|');
    });

    test('is closed as the options say', () {
      for (final (before, after, strategy) in [
        ('|', '(|', 'never'),
        ('|a', '(|)a', 'always'),
        ('| a', '(|) a', 'beforeWhitespace'),
        ('|\ta', '(|)\ta', 'beforeWhitespace'),
        ('|;', '(|;', 'beforeWhitespace'),
        ('|;', '(|);', 'languageDefined'),
      ]) {
        _check(before, '(', after, options: {'autoClosingBrackets': strategy});
      }
      _check('|', '"', '"|', options: {'autoClosingQuotes': 'never'});
      _check('|', '(', '(|)', options: {'autoClosingQuotes': 'never'});
      _check('|', '/*', '/*|', options: {'autoClosingComments': 'never'});
      _check('|', '/*', '/*| */', options: {'autoClosingBrackets': 'never'});
      _check('|', '(*', '(*|', options: {'autoClosingBrackets': 'never'});
    });

    test('is not closed if a closing bracket waits for it', () {
      _check('| )', '(', '(| )');
      _check('| )', '(', '(|) )', options: {'autoClosingBrackets': 'always'});
      _check('| }', '(', '(|) }');
    });

    test('of quotes is not closed behind a word', () {
      _check('a|', "'", "a'|");
      _check('a|', '"', 'a"|');
      _check('a |', "'", "a '|'");
      _check('a|', "'", "a'|'", options: {'autoClosingQuotes': 'always'});
      _check('a|', '(', 'a(|)');
    });

    test('with several characters is closed in a step of its own', () {
      final editor = _Editor('|')..press('begin');
      expect(editor.marked, 'begin|end');
      expect(editor.undoAll(), ['begin', 'begi', '']);

      _check('bega|', 'n', 'began|');
      // All cursors have to be behind the same text.
      _check('begi|\nbegi|', 'n', 'begin|end\nbegin|end');
      _check('begi|\nbeg|', 'n', 'begin|\nbegn|');
      _check('n|', 'n', 'nn|');
    });

    test('is not closed if the text has changed in between', () {
      EditOperationResult type(_Editor editor) =>
          editor.operations.type(.other, editor.selections, const [], 'n');
      void run(_Editor editor, EditOperationResult result) =>
          editor.selections = executeCommands(
            editor.model,
            editor.selections,
            result.commands,
          )!;

      final editor = _Editor('begi|');
      final result = type(editor);
      run(editor, result);
      final selections = editor.selections;
      expect(result.followUp!(selections), isNotNull);
      expect(result.followUp!(const []), isNull);
      expect(result.followUp!(const [Selection(1, 5, 1, 6)]), isNull);
      expect(result.followUp!(const [Selection(1, 5, 1, 5)]), isNull);
      expect(result.followUp!(const [Selection(1, 1, 1, 1)]), isNull);
      editor.model.setValue('begin');
      expect(result.followUp!(selections), isNull);
    });

    test('that contains another one takes its place', () {
      _check('|', '(*', '(*|*)');
      _check('|', '/*', '/*| */');
      // The `)` is not there at each cursor.
      _check('(|)\n(|', '*', '(*|*))\n(*|*)');
    });

    test('of one character contains no other', () {
      _check(
        '|)',
        '(',
        '(|))',
        options: {'autoClosingBrackets': 'always'},
        language: const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(open: '(', close: ')'),
            AutoClosingPairConditional(open: '', close: ')'),
          ],
        ),
      );
    });

    test('is not taken for another one that ends in the same way', () {
      // Neither opening contains the other one, or the closing texts differ.
      const language = LanguageConfiguration(
        autoClosingPairs: [
          AutoClosingPairConditional(open: 'do', close: 'end'),
          AutoClosingPairConditional(open: 'begin', close: 'end'),
          AutoClosingPairConditional(open: 'gi', close: 'od'),
        ],
      );
      const options = {'autoClosingBrackets': 'always'};
      for (final close in ['end', 'od']) {
        _check(
          'begi|$close',
          'n',
          'begin|end$close',
          options: options,
          language: language,
        );
      }
    });

    test('is the first of two with the same opening', () {
      _check(
        '|',
        '(',
        '(|)',
        language: const .new(
          autoClosingPairs: [
            AutoClosingPairConditional(open: '(', close: ')'),
            AutoClosingPairConditional(open: '(', close: ')X'),
          ],
        ),
      );
    });

    test('can depend on the text before', () {
      _check('a|', '<', 'a<|>');
      _check('ab|', '<', 'ab<|');
      _check('|', '<', '<|');
    });

    test('depends on the balance only for brackets', () {
      _check('| "', '"', '"|" "');
      _check('| */', '/*', '/*| */ */');
      // Also if the language has brackets that are quotes or comments
      const language = LanguageConfiguration(
        comments: CommentRule(blockComment: (open: '/*', close: '*/')),
        brackets: [(open: '`', close: "'"), (open: '/*', close: '*/')],
        autoClosingPairs: [
          AutoClosingPairConditional(open: '`', close: "'"),
          AutoClosingPairConditional(open: '/*', close: '*/'),
        ],
      );
      _check("| '", '`', "`|' '", language: language);
      _check('| */', '/*', '/*|*/ */', language: language);
    });

    test('can use every letter and digit', () {
      const digits = '0123456789';
      const letters = 'abcdefghijklmnopqrstuvwxyz';
      _check(
        '$digits$letters|',
        '(',
        '$digits$letters(|)${letters.toUpperCase()}',
        language: LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '$digits$letters(',
              close: ')${letters.toUpperCase()}',
            ),
          ],
        ),
      );
    });
  });

  group('typing over a closing character', () {
    test('that the editor has typed', () {
      _check('|', '()', '()|');
      _check('|', '""', '""|');
      _check('|', '(a)', '(a)|');
      _check('|\n|', '()', '()|\n()|');
      _check('(|)', ')', '()|)');
    });

    test('as the options say', () {
      _check('(|)', ')', '()|', options: {'autoClosingOvertype': 'always'});
      _check('|', '()', '()|)', options: {'autoClosingOvertype': 'never'});
      for (final (before, after) in [
        // Each cursor has to be before one.
        ('(|)\n(|', '()|)\n()|'),
        ('(|)\n(‹)›', '()|)\n()|'),
        ('(|', '()|'),
      ]) {
        _check(before, ')', after, options: {'autoClosingOvertype': 'always'});
      }
      _check('a|a', 'a', 'aa|a', options: {'autoClosingOvertype': 'always'});
    });

    test('does not happen for a quote behind a backslash', () {
      const options = {'autoClosingOvertype': 'always'};
      _check(r'"\|"', '"', r'"\"|"', options: options);
      _check(r'(\|)', ')', r'(\)|', options: options);
      // As upstream, but not on purpose.
      _check(r'\|"', '"', r'\"|', options: options);
    });

    test('starts no step of its own', () {
      final editor = _Editor('|')..press('(a)');
      expect(editor.undoAll(), ['']);
      final other = _Editor('(|)', options: {'autoClosingOvertype': 'always'})
        ..press(' )');
      expect(other.marked, '( )|');
      expect(other.last!.shouldPushStackElementBefore, isFalse);
      expect(other.last!.shouldPushStackElementAfter, isFalse);
      expect(other.last!.type, EditOperationType.typingOther);
    });
  });

  group('surrounding', () {
    test('puts a pair around each selection', () {
      _check('‹ab› ‹c\nd›', '(', '(‹ab›) (‹c\nd›)');
      final editor = _Editor('‹ab›')..press('(');
      expect(editor.type, EditOperationType.other);
      expect(editor.last!.shouldPushStackElementBefore, isTrue);
      expect(editor.last!.shouldPushStackElementAfter, isTrue);
    });

    test('needs a text that is not only white space', () {
      _check('‹ab› |', '(', '(| (|');
      _check('a‹ \t›b', '(', 'a(|b');
      _check('a‹ \n\t ›b', '(', 'a(|b');
      _check('a‹ \nx›b', '(', 'a(‹ \nx›)b');
      // Only what is selected counts.
      _check('a‹ \n ›b', '(', 'a(|b');
      _check('‹ab›', '{', '{|');
    });

    test('does not put quotes around a quote', () {
      _check("‹'›", '"', '"|');
      _check("‹'›", '(', "(‹'›)");
      _check("‹''›", '"', "\"‹''›\"");
      _check('‹a›', '"', '"‹a›"');
      _check("a‹\n'›", '"', "a\"‹\n'›\"");
    });

    test('as the options say', () {
      for (final (strategy, bracket, quote) in [
        ('languageDefined', '(‹a›)', '"‹a›"'),
        ('brackets', '(‹a›)', '"|'),
        ('quotes', '(|', '"‹a›"'),
        ('never', '(|', '"|'),
      ]) {
        _check('‹a›', '(', bracket, options: {'autoSurround': strategy});
        _check('‹a›', '"', quote, options: {'autoSurround': strategy});
      }
    });
  });

  group('the indentation of a line that is typed', () {
    test('goes back for a closing bracket', () {
      _check('  {\n      |', '}', '  {\n  }|');
      _check('  {\n      a|', '}', '  {\n      a}|');
      _check('{\n    |\n{\n    |', '}', '{\n}|\n{\n}|');
      // All lines need a new one.
      _check('{\n    |\na|', '}', '{\n    }|\na}|');
      final editor = _Editor('{\n    |')..press('}');
      expect(editor.last!.shouldPushStackElementBefore, isTrue);
      expect(editor.last!.shouldPushStackElementAfter, isFalse);
      expect(editor.type, EditOperationType.typingOther);
    });

    test('keeps the text before the cursor', () {
      _check('{\n    */|', ')', '{\n*/)|');
      _check('{\n        ‹x›y', '}', '{\n}|y');
    });

    test('goes back for a bracket below a condition, and closes it', () {
      final editor = _Editor('if (x)\n    |')..press('{');
      expect(editor.marked, 'if (x)\n{|}');
      expect(editor.autoClosedCharacters, const [Range(2, 2, 2, 3)]);
      final TypeWithAutoClosingCommand(:pair) =
          editor.last!.commands.single! as TypeWithAutoClosingCommand;
      expect(pair, (
        closeCharacter: const Range(2, 2, 2, 3),
        enclosing: const Range(2, 1, 2, 3),
      ));
      _check(
        'if (x)\n    |',
        '{',
        'if (x)\n{|',
        options: {'autoClosingBrackets': 'never'},
      );
    });

    test('changes before a pair with several characters is closed', () {
      final language = LanguageConfiguration(
        brackets: const [(open: '{', close: '}')],
        autoClosingPairs: const [
          AutoClosingPairConditional(open: 'else', close: 'fi'),
        ],
        indentationRules: IndentationRule(
          increaseIndentPattern: RegExp(r'\{$'),
          decreaseIndentPattern: RegExp(r'^\s*else$'),
        ),
      );
      final editor = _Editor('{\n    els|', language: language)..press('e');
      expect(editor.marked, '{\nelse|fi');
      expect(editor.undoAll(), ['{\nelse', '{\n    els']);
    });

    test('follows the brackets if the rules may not be used', () {
      const options = {'autoIndent': 'brackets'};
      _check('  {\n      |', '}', '  {\n  }|', options: options);
      _check('  begin\n      en|', 'd', '  begin\n  end|', options: options);
      _check('  {\n      a|', '}', '  {\n      a}|', options: options);
      _check('  {\n      |', ')', '  {\n      )|', options: options);
      _check('  {|', '}', '  {}|', options: options);
      _check('  {\n   |a', '}', '  {\n  }|a', options: options);
      _check('\t{\n  |', '}', '\t{\n    }|', options: options);
      // Only with one cursor and without a selection.
      _check('{\n  |\n  |', '}', '{\n  }|\n  }|', options: options);
      _check('{\n  ‹a›', '}', '{\n  }|', options: options);
      _check('  {\n   |', '}', '  {\n   }|', options: {'autoIndent': 'keep'});

      final editor = _Editor('{\n  |', options: options)..press('}');
      expect(editor.last!.shouldPushStackElementBefore, isFalse);
      expect(editor.last!.shouldPushStackElementAfter, isTrue);
      expect(editor.type, EditOperationType.typingOther);
    });
  });

  group('Enter', () {
    test('gives the new line its indentation', () {
      _check('  a|b', '\n', '  a\n  |b');
      _check('  {|', '\n', '  {\n    |');
      _check('  {|}', '\n', '  {\n    |\n  }');
      _check('/**|*/', '\n', '/**\n * |\n*/');
      _check('  * a|', '\n', '  * a\n  * |');
      _check('      return x|', '\n', '      return x\n    ~|');
      _check('a:|', '\n', 'a:\n    +|');
      _check('  ‹a›b', '\n', '  \n  |b');
      _check('{|\na|', '\n', '{\n    |\na\n|');
      final editor = _Editor('a|')..press('\n');
      expect(editor.last!.shouldPushStackElementBefore, isTrue);
      expect(editor.last!.shouldPushStackElementAfter, isFalse);
    });

    test('makes one indentation of what a rule appends', () {
      _check(
        '\t\treturn x|',
        '\n',
        '\t\treturn x\n\t\t|',
        insertSpaces: false,
        language: .new(
          onEnterRules: [
            OnEnterRule(
              beforeText: RegExp(r'^\s*return\b'),
              action: const EnterAction(
                indentAction: .outdent,
                appendText: '    ',
              ),
            ),
          ],
        ),
      );
    });

    test('leaves the white space behind the cursor', () {
      _check('  a|   b', '\n', '  a\n  |   b');
      _check('  a|   ', '\n', '  a\n  |   ');
      _check('  a‹x›  b', '\n', '  a\n  |  b');
    });

    test('gives the text an indentation only once', () {
      _check('  |  a', '\n', '  \n  |a');
      _check(' |   a', '\n', ' \n |a');
      _check('|  a', '\n', '\n|a');
      _check('  |  ', '\n', '  \n  |');
      _check('\t|\ta', '\n', '\t\n\t|a', insertSpaces: false);
      _check('{\n\t|  a', '\n', '{\n\t\n\t|a', insertSpaces: false);
    });

    test('keeps the cursor in the indentation', () {
      _check('{\n |   a', '\n', '{\n \n |   a');
      _check('{\n|  a', '\n', '{\n\n|    a');
      _check('{\n|\ta', '\n', '{\n\n|\ta', insertSpaces: false);
      _check('{\n  |  a', '\n', '{\n  \n\t|a', insertSpaces: false);
    });

    test('does less if the options say so', () {
      for (final (strategy, after) in [
        ('none', '  {\n|'),
        ('keep', '  {\n  |'),
        ('brackets', '  {\n    |'),
        ('advanced', '  {\n    |'),
      ]) {
        _check('  {|', '\n', after, options: {'autoIndent': strategy});
      }
      _check(
        ' \t  a|',
        '\n',
        ' \t  a\n\t  |',
        options: {'autoIndent': 'keep'},
        insertSpaces: false,
      );
      _check(' |  a', '\n', ' \n |  a', options: {'autoIndent': 'keep'});
    });

    test('the indentation of a line that stays empty goes away', () {
      final editor = _Editor('  a|')..press('\n');
      expect(editor.marked, '  a\n  |');
      editor
        ..selections = const [Selection(1, 4, 1, 4)]
        ..press('x');
      expect(editor.marked, '  ax|\n');

      final other = _Editor('  a|');
      other.run(other.enter.insertLineBreak(other.selections));
      expect(other.marked, '  a|\n  ');
      other.press('x');
      expect(other.marked, '  ax|\n');
    });

    test('keeps the indentation without rules', () {
      _check('  a|', '\n', '  a\n  |', language: const .new());
    });

    test('starts lines above and below, and one that the cursor stays at', () {
      void check(
        String before,
        List<ICommand> Function(_Editor editor) commands,
        String after,
      ) {
        final editor = _Editor(before);
        editor.run(commands(editor));
        expect(editor.marked, after, reason: before);
      }

      check(
        'a|b\n  c|',
        (editor) => editor.enter.insertLineBefore(editor.selections),
        '|\nab\n|\n  c',
      );
      check(
        '  {\n  }|',
        (editor) => editor.enter.insertLineBefore(editor.selections),
        '  {\n    |\n  }',
      );
      check(
        '  {|x\n',
        (editor) => editor.enter.insertLineAfter(editor.selections),
        '  {x\n    |\n',
      );
      check(
        '  {|\n',
        (editor) => editor.enter.insertLineAfter(editor.selections),
        '  {\n    |\n',
      );
      check(
        '  {|}',
        (editor) => editor.enter.insertLineBreak(editor.selections),
        '  {|\n    \n  }',
      );
      check(
        '  a|  b',
        (editor) => editor.enter.insertLineBreak(editor.selections),
        '  a|\n    b',
      );
    });
  });

  group('pasting', () {
    void check(
      String before,
      String text,
      String after, {
      bool onNewLine = false,
      List<String>? texts,
      bool isBlock = false,
      Map<String, Object?> options = const {},
    }) {
      final editor = _Editor(before, options: options);
      editor.execute(
        editor.operations.paste(
          editor.selections,
          text,
          pasteOnNewLine: onNewLine,
          multicursorText: texts,
          isBlock: isBlock,
        ),
      );
      expect(editor.marked, after, reason: '$before + $text');
      expect(editor.type, EditOperationType.other);
      expect(editor.last!.shouldPushStackElementBefore, isTrue);
      expect(editor.last!.shouldPushStackElementAfter, isTrue);
    }

    test('gives each cursor all or its own part', () {
      check(
        'a|b‹c›',
        'x\ny',
        'ax\ny|bx\ny|',
        options: {'multiCursorPaste': 'full'},
      );
      check('a|b‹c›', 'x\ny', 'ax|by|');
      check('a|b‹c›', 'x\r\ny\r\n', 'ax|by|');
      check('a|b‹c›', 'x\ny\n\n', 'ax\ny\n\n|bx\ny\n\n|');
      check('a|b‹c›', 'x\ny\nz', 'ax\ny\nz|bx\ny\nz|');
      check('a|b|', 'xy', 'a1|b2|', texts: ['1', '2']);
      check('a|b|', 'xy', 'axy|bxy|', texts: ['1']);
      check('a|', 'x\ny', 'ax\ny|', texts: ['1']);
      check(
        'a|b|',
        'xy',
        'a1|b2|',
        texts: ['1', '2'],
        options: {'multiCursorPaste': 'full'},
      );
      check('a|b|', '1\n2', 'a1\n2|b1\n2|', onNewLine: true);
    });

    test('starts with the first cursor in the text', () {
      final editor = _Editor('a|b|');
      final selections = editor.selections = [...editor.selections.reversed];
      final given = [...selections];
      final commands = editor.operations.paste(given, 'x\ny').commands;
      expect(given, selections);
      editor.selections = [...selections.reversed];
      editor.run([for (final command in commands) command!]);
      expect(editor.model.getValue(), 'axby');
    });

    test('puts a whole line above', () {
      check('a|b', 'x\n', 'x\na|b', onNewLine: true);
      check('|ab', 'x\n', 'x\n|ab', onNewLine: true);
      check('a|b', 'x\n', 'ax\n|b');
      check('a|b', 'x', 'ax|b', onNewLine: true);
      check('a|b', 'x\ny\n', 'ax\ny\n|b', onNewLine: true);
      check('a‹b›', 'x\n', 'ax\n|', onNewLine: true);
      // The first selection turns this off for the others.
      check('a|b\n‹c›\nd|e', 'x\n', 'x\na|b\nx\n|\ndx\n|e', onNewLine: true);
    });

    test('is of a whole text if nobody says otherwise', () {
      final editor = _Editor('a|b\ncd');
      editor.execute(editor.operations.paste(editor.selections, '1\n2'));
      expect(editor.marked, 'a1\n2|b\ncd');
    });

    test('of a block goes to the lines below', () {
      check('a|b\ncd', '1\n2', 'a1b\nc2|d', isBlock: true);
      check('a|b\nc|d', '1\n2', 'a1|b\nc2|d', isBlock: true);
      check(
        'a|b\ncd',
        '1\n2',
        'a1\n2|b\ncd',
        isBlock: true,
        options: {'multiCursorPaste': 'full'},
      );
    });

    test('takes the place of the text in overtype mode if it may', () {
      const options = {'overtypeOnPaste': true};
      check('a|bcd', 'xy', 'axy|bcd', options: options);
      globalInputMode.mode = .overtype;
      check('a|bcd', 'xy', 'axy|d', options: options);
      check(
        'a|bcd\nefgh',
        'x\ny',
        'axcd\ney|gh',
        options: options,
        isBlock: true,
      );
      check('a|bcd', 'xy', 'axy|bcd', options: {'overtypeOnPaste': false});
    });
  });

  group('Tab', () {
    void check(
      String before,
      String after, {
      int indentSize = 4,
      bool insertSpaces = true,
      LanguageConfiguration? language,
    }) {
      final editor = _Editor(
        before,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
        language: language,
      );
      editor.model.tokenization.forceTokenization(editor.model.lineCount);
      editor.run(editor.operations.tab(editor.selections));
      expect(editor.marked, after, reason: before);
    }

    test('goes to the next step of the indentation', () {
      check('a|b', 'a   |b');
      check('abcd|', 'abcd    |');
      check('a|b', 'a |b', indentSize: 2);
      check('a|b', 'a\t|b', insertSpaces: false);
      check('a|b\n  c|', 'a   |b\n  c |');
      check('a‹bc›d', 'a   |d');
    });

    test('indents the lines of a selection', () {
      check('‹ab›', '‹    ab›');
      check('a‹b\nc›d', '    a‹b\n    c›d');
      check('a‹b›', 'a   |');
      check('‹a›b', '    |b');
    });

    test('gives a line without text the indentation of the text', () {
      check('  {\n|', '  {\n    |');
      check('  a\n|', '  a\n  |');
      check('  a\n |', '  a\n  |');
      // Where it has this indentation, it goes on.
      check('  a\n  |', '  a\n    |');
      check('|', '    |');
      check('|', '\t|', insertSpaces: false);
      check('a\n|', 'a\n    |');
    });

    test('looks at the rules for Enter if the others say nothing', () {
      final language = LanguageConfiguration(
        onEnterRules: [
          OnEnterRule(
            beforeText: RegExp(r':$'),
            action: const EnterAction(indentAction: .indent, appendText: ' '),
          ),
        ],
      );
      check('  a:\n \n|', '  a:\n \n     |', language: language);
      check('  a\n|', '  a\n    |', language: language);
      check(' \n|', ' \n    |', language: language);
      check('x:\n|', 'x:\n     |', language: language);
      check(':\n|', ':\n     |', language: language);
    });

    test('has commands that indent and outdent', () {
      final editor = _Editor('  a|\n    ‹b›');
      editor.run(editor.operations.indent(editor.selections));
      expect(editor.marked, '    a|\n    ‹    b›');
      editor.run(editor.operations.outdent(editor.selections));
      expect(editor.marked, 'a|\n    ‹b›');
      final other = _Editor('   a|', options: {'useTabStops': false});
      other.run(other.operations.indent(other.selections));
      expect(other.marked, '       a|');
    });
  });

  group('an input method', () {
    test('replaces the text around the cursor', () {
      void check(
        String before,
        String text,
        int previous,
        int next,
        int delta,
        String after,
      ) {
        final editor = _Editor(before);
        editor.execute(
          editor.operations.compositionType(
            .other,
            editor.selections,
            text,
            replacePrevCharCount: previous,
            replaceNextCharCount: next,
            positionDelta: delta,
          ),
        );
        expect(editor.marked, after, reason: before);
      }

      check('tie|', 'tiê', 3, 0, 0, 'tiê|');
      check('ab|cd', 'X', 1, 1, 0, 'aX|d');
      check('ab|cd', 'XY', 1, 0, -1, 'aX|Ycd');
      // Not beyond the line
      check('a\nb|c\nd', 'X', 9, 9, 0, 'a\nX|\nd');
      check('ka|\nka|', 'か', 2, 0, 0, 'か|\nか|');
      // A cursor with a selection stays.
      final editor = _Editor('ka|‹x›');
      final result = editor.operations.compositionType(
        .other,
        editor.selections,
        'か',
        replacePrevCharCount: 2,
        replaceNextCharCount: 0,
        positionDelta: 0,
      );
      expect(result.commands, [isNotNull, isNull]);
      expect(result.type, EditOperationType.typingOther);
      expect(result.shouldPushStackElementBefore, isTrue);
      expect(result.shouldPushStackElementAfter, isFalse);
      expect(
        editor.operations
            .compositionType(
              .typingOther,
              editor.selections,
              'か',
              replacePrevCharCount: 2,
              replaceNextCharCount: 0,
              positionDelta: 0,
            )
            .shouldPushStackElementBefore,
        isFalse,
      );
    });

    group('replaces only what it names', () {
      for (final (name, before, text, replaced, delta, after) in [
        (
          'at each cursor with the same text',
          'xtie|\ntie|',
          'tiê',
          const ReplacedText(before: 'tie'),
          0,
          'xtiê|\ntiê|',
        ),
        (
          'and nothing at a cursor with other text or less of it',
          'tie|\nabc|\nie|\n|',
          'xyz',
          const ReplacedText(before: 'tie'),
          0,
          'xyz|\nabc|\nie|\n|',
        ),
        (
          'where the begin that stays can be another one',
          'tie|\nabe|\ne|',
          'tiê',
          const ReplacedText(before: 'tie'),
          0,
          'tiê|\nabê|\nê|',
        ),
        (
          'with what is behind the cursor',
          'ab|cd\nab|xd\nab|c',
          'X',
          const ReplacedText(before: 'b', after: 'c'),
          0,
          'aX|d\nab|xd\naX|',
        ),
        (
          'only behind the cursor',
          'ab|cd\n|cd\n|xcd\n|',
          '',
          const ReplacedText(after: 'cd'),
          0,
          'ab|\n|\n|xcd\n|',
        ),
        (
          'and moves the cursor',
          'abc|\nxbc|',
          'dc',
          const ReplacedText(before: 'bc'),
          -1,
          'ad|c\nxd|c',
        ),
        (
          'and types something else where it is not',
          'x |\nyk|\n|',
          '. ',
          const ReplacedText(before: ' ', otherwise: '-'),
          0,
          'x. |\nyk-|\n-|',
        ),
        (
          'and does not move the cursor there',
          'xb|\nyk|zz',
          'cd',
          const ReplacedText(before: 'b', otherwise: '-'),
          -1,
          'xc|d\nyk-|zz',
        ),
        (
          'without the half of a character',
          '😀|\n😃|',
          '😁',
          const ReplacedText(before: '😀'),
          0,
          '😁|\n😃|',
        ),
        (
          'and another character of which a half is the same',
          '😀|\ny😀|\ny😃|\ny🨀|',
          '😁',
          const ReplacedText(before: '😀'),
          0,
          '😁|\ny😁|\ny😃|\ny🨀|',
        ),
        (
          'behind a character of two halves',
          '😀e|\nxe|',
          '😀ê',
          const ReplacedText(before: '😀e'),
          0,
          '😀ê|\nxê|',
        ),
        (
          'and leaves what is selected',
          'ka|‹a›',
          'か',
          const ReplacedText(before: 'ka', otherwise: 'x'),
          0,
          'か|‹a›',
        ),
        (
          'in the place of any selection',
          '‹ab›\n‹c›\n|',
          'x',
          const ReplacedText(),
          0,
          'x|\nx|\nx|',
        ),
        (
          'in the place of the same selection',
          '‹a\nb›\n‹c›\n|\n‹a\nb›',
          'x',
          const ReplacedText(selected: 'a\nb'),
          0,
          'x|\n‹c›\n|\nx|',
        ),
      ]) {
        test(name, () {
          final editor = _Editor(before);
          final result = editor.operations.compositionType(
            .other,
            editor.selections,
            text,
            replacePrevCharCount: 0,
            replaceNextCharCount: 0,
            positionDelta: delta,
            replaced: replaced,
          );
          editor.execute(result);
          expect(editor.marked, after);
          expect(result.type, EditOperationType.typingOther);
          expect(result.shouldPushStackElementBefore, isTrue);
          expect(result.shouldPushStackElementAfter, isFalse);
        });
      }

      test('with line ends of Windows in the selection', () {
        final editor = _Editor('‹a\r\nb›');
        editor.execute(
          editor.operations.compositionType(
            .typingOther,
            editor.selections,
            'x',
            replacePrevCharCount: 0,
            replaceNextCharCount: 0,
            positionDelta: 0,
            replaced: const ReplacedText(selected: 'a\nb'),
          ),
        );
        expect(editor.marked, 'x|');
        expect(editor.last!.shouldPushStackElementBefore, isFalse);
      });
    });

    test('types over a closing character, but closes no pair at first', () {
      EditOperationResult type(_Editor editor, String character) =>
          editor.operations.type(
            .other,
            editor.selections,
            editor.autoClosedCharacters,
            character,
            isDoingComposition: true,
          );
      final editor = _Editor('|');
      editor.execute(type(editor, '('));
      expect(editor.marked, '(|');
      final other = _Editor('|')..press('(');
      other.execute(type(other, ')'));
      expect(other.marked, '()|');
      // Nor in overtype mode, as the text is not final.
      globalInputMode.mode = .overtype;
      final third = _Editor('|ab');
      third.execute(type(third, 'x'));
      expect(third.marked, 'x|ab');
    });

    // The new text is before the cursors, in place of [deleted].
    void checkEnd(
      String before,
      String text,
      String after, {
      List<String> deleted = const [''],
      List<String>? others,
      int start = 0,
      int? end,
      bool closed = false,
      Map<String, Object?> options = const {},
      int? count,
    }) {
      final editor = _Editor(before, options: options);
      editor.execute(
        editor.operations.compositionEnd(
          [
            for (var i = 0; i < (count ?? editor.selections.length); i++)
              CompositionOutcome(
                deletedText: deleted[i % deleted.length],
                deletedSelectionStart: start,
                deletedSelectionEnd: end ?? deleted[i % deleted.length].length,
                insertedText: others == null ? text : others[i],
                insertedTextRange: Range.fromPositions(
                  editor.selections[i].position.delta(0, -text.length),
                  editor.selections[i].position,
                ),
              ),
          ],
          editor.selections,
          [
            if (closed)
              for (final Selection(:position) in editor.selections)
                Range.fromPositions(position, position.delta(0, 1)),
          ],
        ),
      );
      expect(editor.marked, after, reason: '$before + $text $deleted $options');
      if (editor.last case EditOperationResult(
        :final shouldPushStackElementBefore,
        :final shouldPushStackElementAfter,
      )) {
        expect(shouldPushStackElementBefore, isTrue);
        expect(shouldPushStackElementAfter, isFalse);
        expect(editor.type, EditOperationType.typingOther);
      } else {
        expect(after, before);
      }
    }

    test('closes a pair at the end', () {
      checkEnd('(|', '(', '(|)');
      checkEnd('(|\n(|', '(', '(|)\n(|)');
      checkEnd('"|', '"', '"|"');
      checkEnd('(|a', '(', '(|a');
      checkEnd('a"|', '"', 'a"|');
      // The balance of the brackets does not count here.
      checkEnd('(| ))', '(', '(|) ))');
      checkEnd('begin|', 'n', 'begin|end');
      checkEnd('é|', 'é', 'é|');
      checkEnd('((|', '((', '((|');
      checkEnd('(|\nx|', '(', '(|\nx|', others: ['(', 'x']);
      final editor = _Editor('(|');
      expect(
        editor.operations.compositionEnd(null, editor.selections, const []),
        isNull,
      );
      expect(
        editor.operations.compositionEnd(const [], editor.selections, const []),
        isNull,
      );
    });

    test('types over a closing character at the end', () {
      checkEnd('"|"', '"', '"|', closed: true);
      checkEnd('()|)', ')', '()|', closed: true);
      checkEnd('()|)', ')', '()|)');
    });

    test('puts a pair around what was selected', () {
      checkEnd('(|', '(', '(‹a›)', deleted: ['a']);
      checkEnd('(|\n(|', '(', '(‹a›)\n(‹b›)', deleted: ['a', 'b']);
      checkEnd('"|', '"', '"‹a›"', deleted: ['a']);
      checkEnd('"|', '"', '"|', deleted: ["'"]);
      checkEnd('(|', '(', "(‹'›)", deleted: ["'"]);
      checkEnd('{|', '{', '{|', deleted: ['a']);
      checkEnd('(|', '(', '(|', deleted: [' \t']);
      checkEnd('(|', '(', '(‹ b›)', deleted: [' b']);
      // More was deleted than was selected.
      checkEnd('(|', '(', '(|', deleted: ['ab'], start: 1);
      checkEnd('(|', '(', '(|', deleted: ['ab'], end: 1);
      checkEnd('(|\n(|', '(', '(‹a›)\n(|)', deleted: ['a', '']);
      checkEnd('(|\n(|', '(', '(|\n(|', deleted: ['a'], count: 1);
      checkEnd('(|\n(‹a›', '(', '(|\n(‹a›', deleted: ['a']);
      checkEnd(
        '(|',
        '(',
        '(|',
        deleted: ['a'],
        options: {'autoSurround': 'never'},
      );
    });

    test('takes the place of the text behind it in overtype mode', () {
      checkEnd('か|xyz', 'か', 'か|xyz');
      globalInputMode.mode = .overtype;
      checkEnd('か|xyz', 'か', 'か|yz');
      checkEnd('かん|xyz', 'かん', 'かん|z');
      checkEnd('(|', '(', '(|)');
    });
  });
}
