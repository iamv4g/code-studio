import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart' show describeSelection;
import 'indentation.dart';

/// Covers `contrib/linesOperations` and `indentUtils.ts`: runs the commands one
/// after the other in a view model, with several cursors, in a text with two
/// languages.
///
/// `parity/upstream/linesOperations.ts` runs upstream's own actions.
class LinesOperationsScenario extends Scenario {
  const LinesOperationsScenario();

  @override
  String get name => 'linesOperations';

  static const _indents = ['', '', ' ', '  ', '    ', '\t', '\t ', '  \t'];
  static const _texts = [
    ...['if (x)', '} else {', '}', 'foo(', ')', 'a => {', 'x =>', '/**', '/**'],
    ...[' * x', ' */', ' *', '* ', '# x', 'begin', 'end', 'else', 'return x'],
    ...['if x', 'x', 'x', 'y', '"{" + x', '`(` {', '<if (x)', '<begin', '>'],
    ...['', '', '', 'Việt', '😀 =>', '\u00a0', 'const a = {', 'foo;'],
    ...['fooBar_a_B_c', 'ABCd-Ef.gHI', "it's 'x", '__init__', 'FOO BAR9Baz'],
    ...['straße ﬁ_İ', 'ΟΔΟΣ_Σ', '𐐀𐐨B𐐀', 'Ǆx.ǅ_ǆ'],
  ];
  static const _ends = ['', '', '', '', ' ', '\t', ' {', '('];

  /// They have more cases than the others, and would come up too rarely among all.
  static const _wholeLines = [
    LinesCommands.copyLinesUp,
    LinesCommands.copyLinesDown,
    LinesCommands.duplicateSelection,
    LinesCommands.moveLinesUp,
    LinesCommands.moveLinesDown,
    LinesCommands.indentLines,
    LinesCommands.outdentLines,
    LinesCommands.insertLineBefore,
    LinesCommands.insertLineAfter,
  ];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    var indent = pick(_indents);
    return {
      'lines': [
        for (var i = 1 + rng.below(9); i > 0; i--)
          // Some lines without anything, which the commands treat in another way.
          rng.below(7) == 0
              ? ''
              : (rng.below(3) == 0 ? indent = pick(_indents) : indent) +
                    pick(_texts) +
                    pick(_ends),
      ],
      'eol': rng.below(5) == 0 ? '\r\n' : '\n',
      'languages': [
        for (var i = 0; i < 2; i++) rng.below(8) < 7 ? rng.below(2) : 2 + i,
      ],
      'tabSize': 1 + rng.below(8),
      'indentSize': 1 + rng.below(8),
      'insertSpaces': rng.below(2) == 0,
      'options': {
        'autoIndent': rng.below(4) > 0
            ? 'full'
            : pick(const ['none', 'keep', 'brackets', 'advanced']),
        if (rng.below(8) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
        if (rng.below(4) == 0) 'useTabStops': false,
      },
      'tokenized': rng.below(12),
      if (rng.below(2) == 0) 'trimsStrings': rng.below(4) == 0,
      'steps': [
        for (var i = 1 + rng.below(3); i > 0; i--) ...[
          if (rng.below(3) > 0) ...[
            ['select', _selections(rng)],
            [pick(_wholeLines).id, null],
          ],
          ['select', _selections(rng)],
          for (var j = 1 + rng.below(2); j > 0; j--)
            switch (pick(LinesCommands.all).id) {
              final id when id == LinesCommands.trimTrailingWhitespace.id => [
                id,
                rng.below(2) == 0 ? null : {'reason': 'auto-save'},
              ],
              final id => [id, null],
            },
          if (rng.below(4) == 0)
            [
              'type',
              pick(const ['x', ' ', '}']),
            ],
          if (rng.below(3) == 0) ...[
            ['undo', null],
            if (rng.below(2) == 0) ['redo', null],
          ],
        ],
      ],
    };
  }

  /// The place of the start of each selection, and the lines to its end, which is
  /// often the start of a line or before the start of the selection.
  static List<List<int>> _selections(Rng rng) => [
    for (var i = 1 + rng.below(rng.below(3) == 0 ? 5 : 2); i > 0; i--)
      switch ((rng.below(12), rng.below(3) == 0 ? 0 : rng.below(40))) {
        (final line, final column) when rng.below(2) == 0 => [
          line,
          column,
          0,
          column,
        ],
        (final line, final column) => [
          line,
          column,
          rng.below(4),
          rng.below(3) == 0 ? 0 : rng.below(40),
        ],
      },
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final service = TwoLanguages([
      for (final index in input['languages']! as List<Object?>)
        indentationLanguages[index! as int],
    ]);
    final registration = tokenizationRegistry.register(
      TwoLanguages.names.first,
      const TwoLanguagesTokenizer(),
    );
    final previousHandler = errorHandler.unexpectedErrorHandler;
    final errors = <String>[];
    final model = createModel(
      (input['lines']! as List<Object?>).join(input['eol']! as String),
      service,
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize']! as int,
      insertSpaces: input['insertSpaces']! as bool,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel;
    errorHandler.unexpectedErrorHandler = (_, _) => errors.add('unexpected');
    try {
      model.tokenization.forceTokenization(
        1 + (input['tokenized']! as int) % model.lineCount,
      );
      final editor = LinesEditor(
        model,
        viewModel,
        trimsStrings: input['trimsStrings'] as bool?,
      );
      return [
        [
          for (final step in input['steps']! as List<Object?>)
            editor.run(step! as List<Object?>),
        ],
        errors,
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
      errorHandler.unexpectedErrorHandler = previousHandler;
      registration.dispose();
    }
  }
}

/// As much of an editor as the commands need, which the scenario `comments` and the
/// benchmarks use too.
class LinesEditor(
  final TextModel _model,
  @override final ViewModel viewModel, {
  final bool? _trimsStrings,
  List<EditorCommand<Object?>> commands = LinesCommands.all,
}) implements ICommandEditor {
  final _commands = EditorCommandRegistry(commands);

  bool get _isReadOnly => viewModel.cursorConfig.readOnly;

  Object? run(List<Object?> step) {
    var failed = false;
    try {
      switch (step) {
        case ['select', final List<Object?> selections]:
          viewModel.setSelections(kProgramSource, [
            for (final selection in selections)
              _selectionOf((selection! as List<Object?>).cast()),
          ], .notSet);
        case ['type', final String text]:
          viewModel.type(text, kKeyboardSource);
        case ['undo', _]:
          if (!_isReadOnly) _model.undo();
        case ['redo', _]:
          if (!_isReadOnly) _model.redo();
        case ['editor.action.transpose', _]
            when _model.eol != '\n' ||
                viewModel.selections.any(
                  (selection) => _model
                      .getLineContent(selection.positionLineNumber)
                      .contains(RegExp(r'[\ud800-\udfff\u0300-\u036f]')),
                ):
          // Upstream breaks a character of two units, such as the lower case of İ,
          // and a line break of two into two of them. lines_commands_test.dart has
          // these cases.
          break;
        case [final String id, final arguments]:
          execute(id, arguments);
      }
    } catch (_) {
      // Edits that overlap, as those of selections that do
      failed = true;
    }
    return [
      failed,
      _model.getValue(),
      viewModel.selections.map(describeSelection).toList(),
    ];
  }

  void execute(String id, [Object? arguments]) =>
      _commands.execute(id, this, arguments);

  Selection _selectionOf(List<int> numbers) {
    final [line, column, lines, endColumn] = numbers;
    Position at(int line, int column) {
      final lineNumber = 1 + line % _model.lineCount;
      return _model.validatePosition(
        Position(lineNumber, 1 + column % _model.getLineMaxColumn(lineNumber)),
      );
    }

    return .fromPositions(at(line, column), at(line + lines, endColumn));
  }

  @override
  void pushUndoStop() {
    if (!_isReadOnly) _model.pushStackElement();
  }

  @override
  void executeCommands(String source, List<ICommand?> commands) =>
      viewModel.executeCommands(commands, source);

  @override
  void announce(String message) {}

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) {
    if (!_isReadOnly) {
      viewModel.executeEdits(
        source,
        edits,
        (_) => selections,
        .unknown(name: source),
      );
    }
  }

  @override
  final languageFeatures = LanguageFeatures();

  @override
  Object? getSetting(String name) =>
      name == 'files.trimTrailingWhitespaceInRegexAndStrings'
      ? _trimsStrings
      : throw ArgumentError(name);

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      throw UnimplementedError();

  @override
  IQuickInputService? get quickInput => null;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;
}
