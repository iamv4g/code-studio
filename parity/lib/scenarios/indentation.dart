import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/strings.dart' as strings;
import 'package:donaco/src/editor/common/commands/column_selection_paste_command.dart';
import 'package:donaco/src/editor/common/commands/shift_command.dart';
import 'package:donaco/src/editor/common/commands/surround_selection_command.dart';
import 'package:donaco/src/editor/common/commands/trim_trailing_whitespace_command.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/auto_indent.dart';
import 'package:donaco/src/editor/common/languages/enter_action.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/supports/indentation_line_processor.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// The rules of the languages. `parity/upstream/indentation.ts` has the same.
final indentationLanguages = [
  // As TypeScript
  LanguageConfiguration(
    brackets: const [
      (open: r'${', close: '}'),
      (open: '{', close: '}'),
      (open: '[', close: ']'),
      (open: '(', close: ')'),
    ],
    autoClosingPairs: const [
      AutoClosingPairConditional(open: '{', close: '}'),
      AutoClosingPairConditional(open: '(', close: ')'),
    ],
    indentationRules: IndentationRule(
      decreaseIndentPattern: RegExp(r'^((?!.*?\/\*).*\*\/)?\s*[\}\]\)].*$'),
      increaseIndentPattern: RegExp(
        r'''^((?!\/\/).)*(\{([^}"'`]*|(\t|[ ])*\/\/.*)|\([^)"'`]*|\[[^\]"'`]*)$''',
      ),
      unIndentedLinePattern: RegExp(
        r'^(\t|[ ])*[ ]\*[^/]*\*\/\s*$|^(\t|[ ])*[ ]\*\/\s*$|'
        r'^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$',
      ),
      indentNextLinePattern: RegExp(
        r'^((.*=>\s*)|((.*[^\w]+|\s*)(if|while|for)\s*\(.*\)\s*))$',
      ),
    ),
    onEnterRules: [
      OnEnterRule(
        beforeText: RegExp(r'^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$'),
        afterText: RegExp(r'^\s*\*\/$'),
        action: const EnterAction(
          indentAction: .indentOutdent,
          appendText: ' * ',
        ),
      ),
      OnEnterRule(
        beforeText: RegExp(r'^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$'),
        action: const EnterAction(indentAction: .none, appendText: ' * '),
      ),
      OnEnterRule(
        beforeText: RegExp(r'^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$'),
        previousLineText: RegExp(r'(?=^(\s*(\/\*\*|\*)).*)(?=(?!(\s*\*\/)))'),
        action: const EnterAction(indentAction: .none, appendText: '* '),
      ),
      OnEnterRule(
        beforeText: RegExp(r'^(\t|[ ])*[ ]\*\/\s*$'),
        action: const EnterAction(indentAction: .none, removeText: 1),
      ),
    ],
  ),
  // With words for brackets, and each kind of rule for Enter
  LanguageConfiguration(
    brackets: const [(open: 'begin', close: 'end'), (open: '(', close: ')')],
    autoClosingPairs: const [AutoClosingPairConditional(open: '(', close: ')')],
    indentationRules: IndentationRule(
      decreaseIndentPattern: RegExp(r'^\s*(end|else)\b'),
      increaseIndentPattern: RegExp(r'\b(begin|else)\s*$'),
      unIndentedLinePattern: RegExp(r'^\s*#'),
      indentNextLinePattern: RegExp(r'=>\s*$'),
    ),
    onEnterRules: [
      OnEnterRule(
        beforeText: RegExp(r'^\s*return\b.*$'),
        action: const EnterAction(indentAction: .outdent),
      ),
      OnEnterRule(
        beforeText: RegExp(r'\bx$'),
        previousLineText: RegExp(r'^\s*#'),
        action: const EnterAction(indentAction: .none, removeText: 9),
      ),
      OnEnterRule(
        beforeText: RegExp(r'\bif\b.*$'),
        afterText: RegExp(r'^\s*end'),
        action: const EnterAction(indentAction: .indentOutdent),
      ),
      OnEnterRule(
        beforeText: RegExp(r'=>\s*$'),
        action: const EnterAction(
          indentAction: .indent,
          appendText: '  ',
          removeText: 1,
        ),
      ),
    ],
  ),
  // Without rules for the indentation, and with none at all
  const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
  const LanguageConfiguration(),
];

/// Covers the automatic indentation, what Enter does, and the commands that
/// shift, surround and trim lines or paste a block, in a text with two
/// languages.
///
/// Upstream throws for a block without a character that is pasted in the mode
/// that overwrites. Its mode that inserts takes the place there.
class IndentationScenario extends Scenario {
  const IndentationScenario();

  static const _indents = ['', '', ' ', '  ', '    ', '\t', '\t ', '  \t', ' '];
  static const _starts = [
    ...['if (x)', 'for (;;)', '} else {', '}', 'foo(', ')', 'a => {', 'x =>'],
    ...['/**', ' * x', ' */', ' *', '* ', '*/', '// {', '# x', '#', '/* {'],
    ...['begin', 'end', 'else', 'return x', 'if x', 'if', 'x', 'y end'],
    ...['"{" + x', '`(` {', '<if (x)', '<begin', '>', '<', 'a < b {', ''],
    ...['', '', 'const a = {', 'bebegingin', '"bebegingin', 'Việt {', '😀 =>'],
    ...['a <b> c', '} =>', '`x', '"x', '\u00a0', '/**'],
  ];
  static const _ends = [
    '',
    '',
    '',
    ' ',
    '  ',
    '\t',
    ' {',
    ' "',
    ')',
    ' >',
    '(',
  ];

  @override
  String get name => 'indentation';

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    // Most lines go on with the indentation of the one before.
    var indent = pick(_indents);
    final lines = [
      for (var i = 1 + rng.below(9); i > 0; i--)
        (rng.below(3) == 0 ? indent = pick(_indents) : indent) +
            pick(_starts) +
            pick(_ends),
    ];
    final converter = IndentConverter(
      tabSize: 1 + rng.below(8),
      indentSize: 1 + rng.below(8),
      insertSpaces: rng.below(2) == 0,
    );
    if (rng.below(4) == 0) {
      // A line below a condition, for the bracket that opens its block.
      final line = '$indent${pick(const ['if (x)', 'x =>'])}';
      lines
        ..add(line)
        ..add(converter.shiftIndent(strings.getLeadingWhitespace(line)));
    }
    var length = 0;
    final ends = [for (final line in lines) (length += line.length + 1) - 1];
    return {
      'lines': lines,
      'languages': [
        for (var i = 0; i < 2; i++) rng.below(8) < 6 ? rng.below(2) : 2 + i,
      ],
      'tabSize': converter.tabSize,
      'indentSize': converter.indentSize,
      'insertSpaces': converter.insertSpaces,
      'autoIndent': rng.below(4) > 0 ? 4 : rng.below(5),
      'useTabStops': rng.below(3) > 0,
      'character': pick(const ['}', '{', '(', ')', 'd', 'e', 'x', ' ', '*']),
      'indentation': pick(_indents),
      'tokenized': rng.below(12),
      'first': rng.below(8),
      // Otherwise the commands see lines without tokens.
      'describes': rng.below(3) > 0,
      'kind': rng.below(8),
      'flag': rng.below(2) == 0,
      'texts': [
        for (var i = 1 + rng.below(4); i > 0; i--)
          pick(const ['', 'a', '(', 'one', '\t', '😀', 'việt', '日本']),
      ],
      'offsets': [
        for (var i = 1 + rng.below(3); i > 0; i--)
          ...switch (rng.below(4)) {
            // A cursor at the end of the text or of any line. The second number
            // makes the selection empty.
            0 => [length - 1, 0],
            1 => [pick(ends), 0],
            _ => [rng.below(200), rng.below(200)],
          },
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages([
      for (final index in input['languages']! as List<Object?>)
        indentationLanguages[index! as int],
    ]);
    final converter = IndentConverter(
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize']! as int,
      insertSpaces: input['insertSpaces']! as bool,
    );
    final autoIndent =
        EditorAutoIndentStrategy.values[input['autoIndent']! as int];
    final flag = input['flag']! as bool;
    final texts = (input['texts']! as List<Object?>).cast<String>();
    final offsets = (input['offsets']! as List<Object?>).cast<int>();
    final registration = tokenizationRegistry.register(
      'outer',
      const TwoLanguagesTokenizer(),
    );
    final model = createModel(
      (input['lines']! as List<Object?>).join('\n'),
      service,
      tabSize: converter.tabSize,
      indentSize: converter.indentSize,
      insertSpaces: converter.insertSpaces,
      languages: TwoLanguages.names,
    );
    try {
      model.tokenization.forceTokenization(
        1 + (input['tokenized']! as int) % model.lineCount,
      );
      final length = model.getValueLength();
      // As the controller, which puts no cursor in the middle of a surrogate pair.
      Position at(int i) => model.validatePosition(
        model.getPositionAt(offsets[i] % (length + 1)),
      );
      final selections = [
        for (var i = 0; i < offsets.length; i += 2)
          Selection.fromPositions(
            at(i),
            offsets[i + 1] % 3 == 0 ? at(i) : at(i + 1),
          ),
      ];

      // Trims before the others make the tokens of all lines
      final trimmed = [
        for (final range in trimTrailingWhitespace(model, [
          for (final selection in selections) selection.position,
        ], trimInRegexesAndStrings: flag))
          ['$range', null],
      ];

      final indents = AutoIndent(autoIndent, service);
      final view = TextVirtualModel(model);
      final outer = service.getLanguageConfiguration('outer');
      List<Object?> describe(Selection selection) {
        final line = selection.startLineNumber;
        final parts = <Object? Function()>[
          () => [
            for (final honors in [true, false])
              switch (indents.getInheritIndentForLine(
                view,
                line,
                honorIntentionalIndent: honors,
              )) {
                final result? => [
                  result.indentation,
                  result.indents,
                  result.lineNumber,
                ],
                null => null,
              },
          ],
          () => indents.getGoodIndentForLine(
            view,
            model.getLanguageIdAtPosition(line, 1),
            line,
            converter,
          ),
          () =>
              switch (indents.getIndentForEnter(model, selection, converter)) {
                final enter? => [enter.beforeEnter, enter.afterEnter],
                null => null,
              },
          () => indents.getIndentActionForType(
            model,
            selection,
            input['character']! as String,
            converter,
            outer.autoClosingPairs,
          ),
          () => switch (getEnterAction(autoIndent, model, selection, service)) {
            final action? => [
              action.indentAction.index,
              action.appendText,
              action.removeText,
              action.indentation,
            ],
            null => null,
          },
          () => indents.getIndentMetadata(model, line)?.value,
          () {
            final context = IndentationContext(model, selection, service);
            return [
              context.beforeRangeText,
              context.afterRangeText,
              context.previousLineText,
            ];
          },
          () {
            final rules = outer.indentRulesSupport;
            if (rules == null) return null;
            final processed = ProcessedIndentRulesSupport(view, rules, service);
            return [
              for (final indentation in [null, input['indentation']! as String])
                [
                  processed.shouldIncrease(line, indentation),
                  processed.shouldDecrease(line, indentation),
                  processed.shouldIgnore(line, indentation),
                  processed.shouldIndentNextLine(line, indentation),
                ],
            ];
          },
        ];
        // Each of them is sometimes the first one and makes the tokens.
        final first = input['first']! as int;
        return [
          for (var i = 0; i < parts.length; i++)
            parts[(first + i) % parts.length](),
        ];
      }

      final rules = input['describes']! as bool
          ? selections.map(describe).toList()
          : null;
      // Upstream fails with nothing before the selection, which nobody asks for.
      final surrounding = texts.first.isEmpty ? '(' : texts.first;
      final after = executeCommands(model, selections, [
        for (final selection in selections)
          switch (input['kind']! as int) {
            0 => TrimTrailingWhitespaceCommand(selection, [
              for (final selection in selections) selection.position,
            ], trimInRegexesAndStrings: flag),
            1 => SurroundSelectionCommand(
              selection,
              surrounding,
              texts.elementAtOrNull(1) ?? '',
            ),
            2 => CompositionSurroundSelectionCommand(
              selection.position,
              surrounding,
              texts.elementAtOrNull(1) ?? '',
            ),
            3 => ColumnSelectionPasteCommand(
              selection,
              texts,
              tabSize: converter.tabSize,
              overtype: flag,
            ),
            _ => ShiftCommand(
              selection,
              service,
              isUnshift: flag,
              indentConverter: converter,
              useTabStops: input['useTabStops']! as bool,
              autoIndent: autoIndent,
            ),
          },
      ]);
      return [
        trimmed,
        rules,
        after?.map((s) => '$s ${s.direction.index}').toList(),
        model.getValue(),
      ];
    } finally {
      model.dispose();
      registration.dispose();
    }
  }
}

/// Gives each of the two languages its configuration. The first is that of the
/// text.
class TwoLanguages(List<LanguageConfiguration> configurations)
    implements ILanguageConfigurationService {
  static const names = ['outer', 'inner'];

  static final _unknown = ResolvedLanguageConfiguration(
    'unknown',
    const .new(),
  );

  final _resolved = {
    for (final (i, name) in names.indexed)
      name: ResolvedLanguageConfiguration(name, configurations[i]),
  };

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _resolved[languageId] ?? _unknown;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class const _State({
  required final bool inner,

  /// The kind of the token that goes on in the next line.
  required final int kind,
}) implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) =>
      other is _State && other.inner == inner && other.kind == kind;
}

/// The tokens of [TwoLanguages]. `<` and `>` enclose the other language. The
/// kinds of the tokens are 1 for a comment, 2 a string, 3 a regular expression.
/// All count for the tree of the brackets, as with a grammar.
class const TwoLanguagesTokenizer({
  /// Whether it is more like a grammar of VS Code: "`" is for a string that can have
  /// several lines, instead of a regular expression, `//` begins a comment too, and
  /// what begins a comment belongs to it.
  final bool _isLikeGrammar = false,
}) implements ITokenizationSupport {
  static const _longString = 4;
  static const _lineComment = 5;

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => const _State(inner: false, kind: 0);

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    var _State(:inner, :kind) = state as _State;
    final tokens = <int>[];
    for (var i = 0; i <= line.length; i++) {
      final begins =
          _isLikeGrammar &&
          kind == 0 &&
          (line.startsWith('/*', i) || line.startsWith('//', i));
      if (begins) kind = line.startsWith('/*', i) ? 1 : _lineComment;
      final type = switch (kind) {
        _longString => 2,
        _lineComment => 1,
        _ => kind,
      };
      final metadata = (inner ? 2 : 1) | type << 8 | kBalancedBracketsMask;
      if (tokens.isEmpty || i < line.length && tokens.last != metadata) {
        tokens.addAll([i, metadata]);
      }
      if (begins || kind == _lineComment) continue;
      final character = i < line.length ? line[i] : '';
      if (kind == 0) {
        kind = switch (character) {
          '/' when line.startsWith('/*', i) => 1,
          '"' => 2,
          '`' => _isLikeGrammar ? _longString : 3,
          _ => 0,
        };
        inner = character == '<' || inner && character != '>';
      } else if (switch (kind) {
        1 => character == '/' && i > 0 && line[i - 1] == '*',
        2 => character == '"',
        _ => character == '`',
      }) {
        kind = 0;
      }
    }
    return EncodedTokenizationResult(
      .fromList(tokens),
      const [],
      _State(inner: inner, kind: kind == 1 || kind == _longString ? kind : 0),
    );
  }
}
