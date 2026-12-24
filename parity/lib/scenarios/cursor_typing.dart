import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart';
import 'indentation.dart';

/// The languages, with the rules for lines of [indentationLanguages].
/// `parity/upstream/cursorTyping.ts` has the same.
final typingLanguages = [
  LanguageConfiguration(
    comments: const CommentRule(
      lineComment: .new(comment: '//'),
      blockComment: (open: '/*', close: '*/'),
    ),
    brackets: indentationLanguages[0].brackets,
    autoClosingPairs: const [
      AutoClosingPairConditional(open: '{', close: '}'),
      AutoClosingPairConditional(open: '[', close: ']'),
      AutoClosingPairConditional(open: '(', close: ')'),
      AutoClosingPairConditional(
        open: "'",
        close: "'",
        notIn: ['string', 'comment'],
      ),
      AutoClosingPairConditional(open: '"', close: '"', notIn: ['string']),
      AutoClosingPairConditional(
        open: '`',
        close: '`',
        notIn: ['string', 'comment'],
      ),
      AutoClosingPairConditional(open: '/**', close: ' */', notIn: ['string']),
    ],
    surroundingPairs: const [
      AutoClosingPair(open: '{', close: '}'),
      AutoClosingPair(open: '(', close: ')'),
      AutoClosingPair(open: '"', close: '"'),
      AutoClosingPair(open: "'", close: "'"),
      AutoClosingPair(open: '<', close: '>'),
    ],
    indentationRules: indentationLanguages[0].indentationRules,
    onEnterRules: indentationLanguages[0].onEnterRules,
  ),
  // Pairs with several characters, which contain each other
  LanguageConfiguration(
    brackets: indentationLanguages[1].brackets,
    autoClosingPairs: [
      const AutoClosingPairConditional(open: '(', close: ')'),
      const AutoClosingPairConditional(
        open: '(*',
        close: '*)',
        notIn: ['string'],
      ),
      const AutoClosingPairConditional(
        open: 'begin',
        close: 'end',
        notIn: ['comment'],
      ),
      // This one also moves its line to the left.
      const AutoClosingPairConditional(open: 'else', close: ' fi'),
      const AutoClosingPairConditional(
        open: '"',
        close: '"',
        notIn: ['string'],
      ),
      const AutoClosingPairConditional(
        open: 'f"',
        close: '"',
        notIn: ['string'],
      ),
      AutoClosingPairConditional(
        open: '{',
        close: '}',
        beforeText: RegExp(r'^\s*x*\{$'),
      ),
    ],
    surroundingPairs: const [
      AutoClosingPair(open: '(', close: ')'),
      AutoClosingPair(open: '*', close: '**'),
      AutoClosingPair(open: '"', close: '"'),
    ],
    autoCloseBefore: ' x)',
    indentationRules: indentationLanguages[1].indentationRules,
    onEnterRules: indentationLanguages[1].onEnterRules,
  ),
  indentationLanguages[2],
  indentationLanguages[3],
];

/// What input methods show one after the other. Each text replaces the one
/// before it.
const _compositions = [
  // Vietnamese, with the keys of Telex and VNI, composed and decomposed
  ['t', 'ti', 'tie', 'tiê', 'tiên', 'tiêng', 'tiếng'],
  ['h', 'ho', 'hoa', 'hoà'],
  ['a', 'a\u0302', 'a\u0302\u0301'],
  ['d', 'đ'],
  ['u', 'ư', 'ươ', 'uơ', 'ươ'],
  // Japanese and Chinese, longer and shorter
  ['k', 'か', 'かn', 'かん', 'かんj', 'かんじ', '漢字'],
  ['n', 'ni', "ni'", '你'],
  ['s', '𠮷'],
  // A dead key, one that ends with a character that closes, and one that is
  // cancelled
  ['´', 'é'],
  ['¨', '"'],
  ['´', "'"],
  ['x', '('],
  ['x', ')'],
  ['x', ''],
  ['"'],
  ['('],
  ['{'],
];

/// Covers `cursorTypeOperations.ts` and `cursorTypeEditOperations.ts`: a
/// sequence of keys, texts that are pasted and input methods, at one or several
/// cursors in a text with two languages.
///
/// The operations run as the controller runs them, with the steps to undo and
/// the closing characters that the editor has typed.
class CursorTypingScenario extends Scenario {
  const CursorTypingScenario();

  static const _fragments = [
    ...['foo', 'x', ' ', ' ', '  ', '\t', '()', '{}', '""', "''", '(', ')'],
    ...['{', '}', '"', "'", '`', '/*', '/**', '*/', ' * ', '//', '(*', '*)'],
    ...['if (x)', 'x =>', 'begi', 'begin', 'end', 'en', 'f', r'\', 'return x'],
    ...['tiếng', 'e\u0301', '漢', '😀', 'שלום', '<', '>', '#', '', '', ''],
  ];
  static const _characters = [
    ...['(', '(', ')', ')', '{', '{', '}', '}', '[', ']', '"', '"', "'", '`'],
    ...['*', '*', '/', 'n', 'd', 'e', 'x', 'f', ' ', ' ', '\n', '\n', '\n'],
    ...['<', 'é', '漢', '😀', r'\'],
  ];

  /// Keys that have a meaning together: pairs that are typed over, openings with
  /// several characters, and brackets that close those of a line above.
  static const _sequences = [
    ['(', ')'],
    ['"', '"'],
    ['{', '}'],
    ['{', '\n'],
    ['(', '*', '*', ')'],
    ['/', '*', '*'],
    [' ', '/', '*', '*', '\n', 'x', '\n'],
    ['f', '"', '"'],
    ['b', 'e', 'g', 'i', 'n'],
    [' ', 'b', 'e', 'g', 'i', 'n', '\n', 'x', '\n', 'e', 'n', 'd'],
    ['{', '\n', 'x', '\n', '}'],
    // Moves back to the indentation of the condition
    ['if (x)', '\n', '{'],
    ['if (x)', '\n', '{', '\n', 'x', '\n', '}'],
    ['\n', '}'],
    ['\n', ')'],
    ['x', '\n', 'e', 'n', 'd'],
    ['begin', '\n', 'x', '\n', 'els', 'e', '\n'],
    [' ', ' ', 'x'],
    ['x', ' ', 'y', ' ', ' '],
  ];

  @override
  String get name => 'cursorTyping';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    String name(List<Enum> values) => pick(values).name;
    String text(int max) =>
        [for (var i = rng.below(max + 1); i > 0; i--) pick(_fragments)].join();
    String line() =>
        pick(const ['', '', ' ', '  ', '    ', '\t', '\t\t', ' \t']) + text(4);
    // Mostly the defaults, with which the most happens.
    String strategy() => rng.below(3) > 0
        ? 'languageDefined'
        : name(EditorAutoClosingStrategy.values);
    List<int> offsets() => [
      for (var i = rng.below(2) == 0 ? 1 : 1 + rng.below(4); i > 0; i--) ...[
        rng.below(200),
        rng.below(200),
      ],
    ];
    Object? step() => switch (rng.below(18)) {
      0 => [
        'paste',
        pick(const ['x', 'x\n', 'x\ny', 'x\r\ny\r\n', '', '\n', 'a b\nc\n']),
        rng.below(2) == 0,
        pick(const [
          null,
          ['1', '2'],
          ['1', '2\n', '3'],
        ]),
        false,
      ],
      1 => [
        'paste',
        pick(const ['x', 'ab\nc', 'ab\n\nc']),
        false,
        null,
        true,
      ],
      2 => ['tab'],
      3 => [
        pick(const ['indent', 'outdent']),
      ],
      4 || 5 => [
        'compose',
        pick(_compositions),
        // How often a step puts the cursor inside of the text, and what the
        // end says about the selected text.
        rng.below(4),
        rng.below(8),
      ],
      6 => [
        pick(const ['before', 'after', 'break']),
      ],
      7 => ['move', offsets()],
      8 => [
        'replace',
        pick(const ['y', '', 'ộ', '((']),
        rng.below(4),
        rng.below(3),
        -rng.below(2),
      ],
      9 => [
        'only',
        pick(const ['(', ' ', 'ab', '\n']),
      ],
      10 || 11 || 12 => ['type', ...pick(_sequences)],
      _ => ['type', pick(_characters)],
    };
    return {
      'lines': [for (var i = 1 + rng.below(6); i > 0; i--) line()],
      'languages': [
        for (var i = 0; i < 2; i++) rng.below(8) < 7 ? rng.below(2) : 2 + i,
      ],
      'tabSize': 1 + rng.below(5),
      'indentSize': 1 + rng.below(5),
      'insertSpaces': rng.below(2) == 0,
      'overtypes': rng.below(5) == 0,
      'options': {
        'autoIndent': rng.below(2) == 0
            ? 'full'
            : name(EditorAutoIndentStrategy.values),
        'autoClosingBrackets': strategy(),
        'autoClosingQuotes': strategy(),
        'autoClosingComments': strategy(),
        'autoClosingOvertype': rng.below(2) == 0
            ? 'auto'
            : name(EditorAutoClosingEditStrategy.values),
        'autoSurround': rng.below(2) == 0
            ? 'languageDefined'
            : name(EditorAutoSurroundStrategy.values),
        'multiCursorPaste': name(MultiCursorPaste.values),
        'overtypeOnPaste': rng.below(2) == 0,
        'useTabStops': rng.below(3) > 0,
      },
      'tokenized': rng.below(8),
      // Whether the editor has the time to make all tokens between two keys
      'rests': rng.below(4) > 0,
      'offsets': offsets(),
      'steps': [for (var i = 1 + rng.below(8); i > 0; i--) step()],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registration = tokenizationRegistry.register(
      TwoLanguages.names.first,
      const TwoLanguagesTokenizer(),
    );
    final previous = errorHandler.unexpectedErrorHandler;
    // A command that fails, as the one that types over a selection with
    // nothing, is ignored.
    errorHandler.unexpectedErrorHandler = (_, _) {};
    globalInputMode.mode = input['overtypes']! as bool ? .overtype : .insert;
    final run = _Run(input);
    try {
      return run.run();
    } finally {
      run.model.dispose();
      globalInputMode.mode = .insert;
      errorHandler.unexpectedErrorHandler = previous;
      registration.dispose();
    }
  }
}

class _Run(final Map<String, Object?> input) {
  late final _service = TwoLanguages([
    for (final index in input['languages']! as List<Object?>)
      typingLanguages[index! as int],
  ]);
  late final TextModel model = createModel(
    (input['lines']! as List<Object?>).join('\n'),
    _service,
    tabSize: input['tabSize']! as int,
    indentSize: input['indentSize']! as int,
    insertSpaces: input['insertSpaces']! as bool,
    languages: TwoLanguages.names,
  );
  late final _operations = TypeOperations(
    CursorConfiguration(
      TwoLanguages.names.first,
      model.options,
      computeOptions(input['options']! as Map<String, Object?>),
      _service,
    ),
    model,
  );

  List<Selection> _selections = [];
  EditOperationType _type = .other;

  /// The tracked ranges of the closing characters that the editor has typed.
  final _closed = <String>[];
  final _results = <Object?>[];

  Object? run() {
    model.tokenization.forceTokenization(
      1 + (input['tokenized']! as int) % model.lineCount,
    );
    _move(input['offsets']! as List<Object?>);
    for (final step in input['steps']! as List<Object?>) {
      try {
        _step(step! as List<Object?>);
      } on ArgumentError {
        // The edits overlap only when the model has moved them out of the middle
        // of a surrogate pair.
        return [_results, 'overlapping'];
      }
      if (_selections.isEmpty) break;
    }

    final undone = <String>[];
    while (model.canUndo && undone.length < 40) {
      model.undo();
      undone.add(model.getValue());
    }
    var redone = 0;
    while (model.canRedo && redone < 40) {
      model.redo();
      redone++;
    }
    return [_results, undone, redone, model.getValue()];
  }

  void _move(List<Object?> offsets) {
    final length = model.getValueLength();
    Position at(int i) => model.validatePosition(
      model.getPositionAt((offsets[i]! as int) % (length + 1)),
    );
    _selections = [
      for (var i = 0; i < offsets.length; i += 2)
        Selection.fromPositions(
          at(i),
          (offsets[i + 1]! as int) % 3 > 0 ? at(i) : at(i + 1),
        ),
    ];
    _type = .other;
  }

  List<Range> get _autoClosedCharacters => [
    for (final id in _closed)
      if (model.getTrackedRange(id) case final range? when !range.isEmpty)
        range,
  ];

  /// Makes the tokens, as the editor does in the background.
  void _rest() {
    if (input['rests']! as bool) {
      model.tokenization.forceTokenization(model.lineCount);
    }
  }

  void _step(List<Object?> step) {
    _rest();
    switch (step) {
      case ['type', ...final characters]:
        for (final character in characters.cast<String>()) {
          _rest();
          _execute(
            _operations.type(
              _type,
              _selections,
              _autoClosedCharacters,
              character,
            ),
          );
        }
      case ['only', final String text]:
        _execute(_operations.typeWithoutInterceptors(_type, _selections, text));
      case ['tab']:
        _run(_operations.tab(_selections));
      case ['indent']:
        _run(_operations.indent(_selections));
      case ['outdent']:
        _run(_operations.outdent(_selections));
      case ['before']:
        _run(_enter.insertLineBefore(_selections));
      case ['after']:
        _run(_enter.insertLineAfter(_selections));
      case ['break']:
        _run(_enter.insertLineBreak(_selections));
      case [
        'paste',
        final String text,
        final bool onNewLine,
        final List<Object?>? texts,
        final bool isBlock,
      ]:
        _execute(
          _operations.paste(
            _selections,
            text,
            pasteOnNewLine: onNewLine,
            multicursorText: texts?.cast(),
            isBlock: isBlock,
          ),
        );
      case [
        'replace',
        final String text,
        final int before,
        final int after,
        final int delta,
      ]:
        _replace(text, before, after, delta);
      case [
        'compose',
        final List<Object?> texts,
        final int inside,
        final int outcome,
      ]:
        _compose(texts.cast(), inside, outcome);
      case ['move', final List<Object?> offsets]:
        _move(offsets);
      default:
        throw UnimplementedError('$step');
    }
  }

  EnterOperation get _enter => EnterOperation(_operations.config, model);

  void _replace(String text, int before, int after, int delta) => _execute(
    _operations.compositionType(
      _type,
      _selections,
      text,
      replacePrevCharCount: before,
      replaceNextCharCount: after,
      positionDelta: delta,
    ),
  );

  void _compose(List<String> texts, int inside, int outcome) {
    final deleted = [
      for (final selection in _selections) model.getValueInRange(selection),
    ];
    _execute(
      _operations.type(
        _type,
        _selections,
        _autoClosedCharacters,
        texts.first,
        isDoingComposition: true,
      ),
    );
    var delta = 0;
    for (var i = 1; i < texts.length; i++) {
      // The cursor is before the last character sometimes, but not at the end.
      final next = i < texts.length - 1 && i % 4 == inside ? -1 : 0;
      _replace(texts[i], texts[i - 1].length + delta, -delta, next);
      delta = next;
    }
    final text = texts.last;
    _execute(
      _operations.compositionEnd(
        outcome == 0
            ? null
            : [
                for (final (i, selection) in _selections.indexed)
                  CompositionOutcome(
                    deletedText: outcome == 1 ? '' : deleted[i],
                    deletedSelectionStart: outcome == 2 ? 1 : 0,
                    deletedSelectionEnd:
                        deleted[i].length - (outcome == 3 ? 1 : 0),
                    insertedText: outcome == 4 && i > 0 ? '$text ' : text,
                    insertedSelectionStart: text.length,
                    insertedSelectionEnd: text.length,
                    insertedTextRange: Range.fromPositions(
                      selection.position.delta(0, -text.length),
                      selection.position,
                    ),
                  ),
              ],
        _selections,
        _autoClosedCharacters,
      ),
    );
  }

  /// Runs commands that are no operation of their own, as the controller.
  void _run(List<ICommand> commands) => _execute(
    EditOperationResult(
      .other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    ),
  );

  void _execute(EditOperationResult? result) {
    if (result == null) {
      _results.add(null);
      return;
    }
    if (_selections.isEmpty) return;
    if (result.shouldPushStackElementBefore) {
      model.pushStackElement();
    }
    final after = executeCommands(model, _selections, result.commands);
    if (result.shouldPushStackElementAfter) {
      model.pushStackElement();
    }
    _type = result.type;
    // The controller makes them valid too.
    _selections = [
      for (final selection in after ?? _selections)
        Selection.fromRange(
          model.validateRange(selection),
          selection.direction,
        ),
    ];
    final pairs = [
      for (final command in result.commands)
        if (command case TypeWithAutoClosingCommand(:final pair?)) pair,
    ];
    for (final (:closeCharacter, enclosing: _) in pairs) {
      _closed.add(
        model.setTrackedRange(
          null,
          closeCharacter,
          .neverGrowsWhenTypingAtEdges,
        )!,
      );
    }
    _results.add([
      result.type.index,
      result.shouldPushStackElementBefore,
      result.shouldPushStackElementAfter,
      result.followUp != null,
      after?.map(describeSelection).toList(),
      model.getValue(),
      [
        for (final (:closeCharacter, :enclosing) in pairs)
          ['$closeCharacter', '$enclosing'],
      ],
    ]);
    if (after != null && result.followUp != null) {
      _execute(result.followUp!(_selections));
    }
  }
}
