import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/indentation/browser/auto_indent_on_paste.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'indentation.dart'
    show TwoLanguages, TwoLanguagesTokenizer, indentationLanguages;
import 'lines_operations.dart' show LinesEditor;

/// Covers `contrib/indentation`: runs the commands one after the other in a view
/// model, with several cursors, in a text with two languages and with strings that have
/// several lines.
///
/// `parity/upstream/indentationCommands.ts` runs upstream's own actions, and corrects
/// what VS Code gets wrong.
class IndentationCommandsScenario extends Scenario {
  const IndentationCommandsScenario();

  @override
  String get name => 'indentationCommands';

  static const _indents = ['', '', ' ', '  ', '    ', '\t', '\t ', '  \t'];
  static const _texts = [
    ...['if (x)', 'if (x)', 'for (;;)', 'x =>', '} else {', '}', '}', '});'],
    ...['foo(', ')', 'a => {', 'f() {', '{', 'x', 'x', 'x', 'foo();', '};'],
    ...['/**', ' * x', ' */', ' *', '* ', '/* {', '// {', '# x', '# x {'],
    ...['// why', '// why', '/* why */', '{', '{', '} while (x)', '{ x }'],
    ...['begin', 'begin', 'end', 'end', 'else', 'return x', 'y =>'],
    ...['`', '`', '`;', 'x = `', '` + `', '"{" + x', '`{` {', '<if (x)', '>'],
    ...['', '', '', '', 'Việt {', '😀 =>', '\u00a0', 'a <b> c {', '} =>'],
  ];
  static const _ends = ['', '', '', '', '', '', ' ', '\t', ' {', '('];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    var indent = pick(_indents);
    return {
      'lines': [
        for (var i = 1 + rng.below(12); i > 0; i--)
          (rng.below(3) == 0 ? indent = pick(_indents) : indent) +
              pick(_texts) +
              pick(_ends) +
              // So long that upstream does not make its tokens without being asked.
              (rng.below(200) == 0 ? 'x' * 2048 : ''),
      ],
      'languages': [
        for (var i = 0; i < 2; i++) rng.below(8) < 7 ? rng.below(2) : 2 + i,
      ],
      'tabSize': 1 + rng.below(8),
      'indentSize': rng.below(2) == 0 ? null : 1 + rng.below(8),
      'insertSpaces': rng.below(2) == 0,
      'options': {
        if (rng.below(8) == 0) 'multiCursorMergeOverlapping': false,
        if (rng.below(16) == 0) 'readOnly': true,
        if (rng.below(2) == 0) 'autoIndentOnPasteWithinString': false,
        if (rng.below(8) == 0) 'autoIndent': 'advanced',
      },
      'settings': {
        if (rng.below(2) == 0)
          'tabSize': pick(const [2, 8, 0, 101, 3.7, '6', 'x', null, true]),
        if (rng.below(2) == 0)
          'insertSpaces': pick(const [true, false, 'false', 'x', '', 0]),
      },
      'eol': rng.below(4) == 0 ? '\r\n' : '\n',
      // The rest has no tokens.
      'tokenized': rng.below(12),
      'steps': [
        for (var i = 1 + rng.below(4); i > 0; i--) ...[
          if (rng.below(4) > 0) ['select', _selections(rng)],
          switch (rng.below(2) == 0
              ? IndentationCommands.reindentSelectedLines
              : pick(IndentationCommands.all)) {
            // Without a size the user is asked, and cancels.
            final ChangeIndentationSizeEditorCommand command
                when rng.below(4) > 0 =>
              [
                command.id,
                {'tabSize': 1 + rng.below(8)},
              ],
            final command => [command.id, null],
          },
          if (rng.below(3) == 0) ...[
            if (rng.below(3) > 0) ['select', _selections(rng).sublist(0, 1)],
            [
              'paste',
              [
                for (var i = 1 + rng.below(5); i > 0; i--)
                  '${pick(_indents)}${pick(_texts)}${pick(_ends)}',
                if (rng.below(2) == 0) '',
              ].join('\n'),
            ],
          ],
          if (rng.below(8) == 0)
            [
              'type',
              pick(const ['x', ' ', '`']),
            ],
          if (rng.below(4) == 0) ...[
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
      switch ((rng.below(12), rng.below(3) == 0 ? 0 : rng.below(12))) {
        (final line, final column) when rng.below(2) == 0 => [
          line,
          column,
          0,
          column,
        ],
        (final line, final column) => [
          line,
          column,
          rng.below(5),
          rng.below(3) == 0 ? 0 : rng.below(12),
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
      const TwoLanguagesTokenizer(isLikeGrammar: true),
    );
    final model = createModel(
      (input['lines']! as List<Object?>).join(input['eol']! as String),
      service,
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize'] as int?,
      insertSpaces: input['insertSpaces']! as bool,
      languages: TwoLanguages.names,
    );
    final viewModel = createViewContext(
      model,
      input['options']! as Map<String, Object?>,
      service,
    ).viewModel;
    final previousHandler = errorHandler.unexpectedErrorHandler;
    final errors = <String>[];
    errorHandler.unexpectedErrorHandler = (_, _) => errors.add('unexpected');
    try {
      if (input['tokenized']! as int case final line && > 0) {
        model.tokenization.forceTokenization(1 + line % model.lineCount);
      }
      final editor = _Editor(
        model,
        viewModel,
        input['settings']! as Map<String, Object?>,
        withinString:
            (input['options']! as Map)['autoIndentOnPasteWithinString']
                as bool? ??
            true,
      );
      final results = [
        for (final step in (input['steps']! as List).cast<List<Object?>>())
          () {
            final version = model.versionId;
            final result = editor.run(step);
            if (!const [
              'select',
              'type',
              'undo',
              'redo',
            ].contains(step.first)) {
              model.tokenization.forceTokenization(model.lineCount);
            }
            final options = model.options;
            return [
              result,
              model.versionId != version,
              options.tabSize,
              options.indentSize,
              options.insertSpaces,
            ];
          }(),
      ];
      return [results, errors, editor.quickInput.lists];
    } finally {
      viewModel.dispose();
      model.dispose();
      errorHandler.unexpectedErrorHandler = previousHandler;
      registration.dispose();
    }
  }
}

class _Editor(
  super.model,
  super.viewModel,
  final Map<String, Object?> _settings, {
  required final bool _withinString,
}) extends LinesEditor {
  this : super(commands: IndentationCommands.all);

  @override
  void execute(String id, [Object? arguments]) {
    if (id != 'paste') return super.execute(id, arguments);
    if (viewModel.cursorConfig.readOnly) return;
    final start = viewModel.selections.first.startPosition;
    viewModel.paste(
      arguments! as String,
      pasteOnNewLine: false,
      source: kKeyboardSource,
    );
    indentPastedText(
      this,
      .fromPositions(start, viewModel.selections.first.startPosition),
      withinString: _withinString,
    );
  }

  @override
  final _Lists quickInput = _Lists();

  @override
  Object? getSetting(String name) =>
      _settings[name.substring('editor.'.length)];
}

/// Notes down the lists. The user cancels each one.
class _Lists() implements IQuickInputService {
  final List<Object> lists = [];

  @override
  Future<T?> pick<T extends Object>(
    List<QuickPickItem<T>> items, {
    required String placeholder,
    QuickPickItem<T>? active,
  }) async {
    lists.add([
      [
        for (final item in items) [item.label, item.description],
      ],
      placeholder,
      active?.label,
    ]);
    return null;
  }
}
