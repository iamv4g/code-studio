import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_delete_operations.dart';
import 'package:donaco/src/editor/common/cursor/cursor_word_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/character_pair.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart';

const _words = [
  ...['a', 'foo', 'Bar', 'HTMLTag', 'x9Y', '_', '__', '-', '--', '9'],
  ...[' ', ' ', '  ', '   ', '\t', '\n', '\n', '\n  ', '.', '.', '::', ','],
  ...['(', ')', '()', '""', "''", '"', "'", '{}', '😀', 'שלום', 'テスト'],
  ...['tiếng', 'Việt', 'e\u0301'],
];

String _text(Rng rng, int max, [List<String> words = _words]) => [
  for (var i = rng.below(max + 1); i > 0; i--) words[rng.below(words.length)],
].join();

const _pairs = [('(', ')'), ('{', '}'), ('"', '"'), ("'", "'"), ('x(', ')')];

/// Splits also inside of words, as `Intl.Segmenter` does for languages that are
/// written without spaces.
Iterable<WordSegment> _segment(String line) => [
  for (final match in RegExp('[A-Za-z]{1,2}|[^A-Za-z]+').allMatches(line))
    WordSegment(
      segment: match[0]!,
      index: match.start,
      isWordLike: RegExp('^[A-Za-z]').hasMatch(match[0]!),
    ),
];

Object? _describeRange(Range? range) =>
    range == null ? null : describeRange(range);

/// Covers `cursorWordOperations.ts`, also in a view with wrapped lines.
///
/// It leaves out half of a surrogate pair; see `port/notes/cursor.md` on
/// `getWordAtPosition`.
class CursorWordsScenario extends Scenario {
  const CursorWordsScenario();

  @override
  String get name => 'cursorWords';

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(3) == 0 ? 30 : 12),
    'width': rng.below(2) == 0 ? 0 : 1 + rng.below(12),
    'indent': rng.below(3),
    'separators': [
      kUsualWordSeparators,
      kUsualWordSeparators,
      '.',
      '',
    ][rng.below(4)],
    'segments': rng.below(3) == 0,
    'delete': rng.below(3),
    'brackets': rng.below(4),
    'quotes': rng.below(4),
    'pairs': [
      for (final (open, close) in _pairs)
        if (rng.below(4) > 0) [open, close],
    ],
    'offsets': [for (var i = 0; i < 6; i++) rng.below(1 << 20)],
    'start': [for (var i = 0; i < 2; i++) rng.below(1 << 20)],
    'closed': [for (var i = rng.below(4); i > 0; i--) rng.below(1 << 20)],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(input['text']! as String, configurations);
    final previous = WordCharacterClassifier.createSegmenter;
    WordCharacterClassifier.createSegmenter = (_) => _segment;
    try {
      final view = input['width'] == 0
          ? model
          : WrappedView(model, input['width']! as int, input['indent']! as int);
      final classifier = WordCharacterClassifier(
        input['separators']! as String,
        input['segments']! as bool ? const ['short'] : const [],
      );
      final length = model.getValueLength();
      Position at(Object? offset) =>
          model.getPositionAt((offset! as int) % (length + 1));
      final positions = [
        for (final offset in input['offsets']! as List<Object?>) at(offset),
      ];
      final [start, end] = [
        for (final offset in input['start']! as List<Object?>) at(offset),
      ];
      final cursor = SingleCursorState(
        Range.fromPositions(start, end),
        .word,
        0,
        end,
        0,
      );
      DeleteWordContext context({required bool whitespaceHeuristics}) =>
          DeleteWordContext(
            whitespaceHeuristics: whitespaceHeuristics,
            autoClosingDelete: .values[input['delete']! as int],
            autoClosingBrackets: .values[input['brackets']! as int],
            autoClosingQuotes: .values[input['quotes']! as int],
            autoClosingPairs: AutoClosingPairs(
              CharacterPairSupport(
                LanguageConfiguration(
                  autoClosingPairs: [
                    for (final pair in input['pairs']! as List<Object?>)
                      if (pair case [final String open, final String close])
                        AutoClosingPairConditional(open: open, close: close),
                  ],
                ),
              ).autoClosingPairs,
            ),
            autoClosedCharacters: [
              for (final offset in input['closed']! as List<Object?>)
                Range.fromPositions(
                  positions[(offset! as int) % positions.length],
                ),
            ],
          );
      final contexts = [
        context(whitespaceHeuristics: false),
        context(whitespaceHeuristics: true),
      ];

      final result = <Object?>[];
      final words = WordPartOperations(classifier, model);
      for (final position in positions) {
        for (final selection in [
          Selection.fromPositions(position),
          Selection.fromPositions(start, position),
        ]) {
          result.add([
            for (final context in contexts) ...[
              for (final type in WordNavigationType.values) ...[
                _describeRange(words.deleteWordLeft(selection, context, type)),
                _describeRange(words.deleteWordRight(selection, context, type)),
              ],
              // Upstream has no result at the start of the text, where the
              // command deletes nothing.
              _describeRange(
                selection.isEmpty && position == const Position(1, 1)
                    ? null
                    : words.deleteWordPartLeft(selection, context),
              ),
              _describeRange(words.deleteWordPartRight(selection, context)),
            ],
            _describeRange(words.deleteInsideWord(selection)),
            _describeRange(words.deleteInsideWord(selection, onlyWord: true)),
          ]);
        }
        final word = words.getWordAtPosition(position);
        result.add(
          word == null ? null : [word.word, word.startColumn, word.endColumn],
        );
      }
      // The operations of the cursor also run in the view.
      final inView = WordPartOperations(classifier, view);
      for (final modelPosition in positions) {
        final position = view is WrappedView
            ? view.convertModelPositionToViewPosition(modelPosition)
            : modelPosition;
        result.add([
          for (final type in WordNavigationType.values) ...[
            for (final hasMulticursor in const [false, true])
              describePosition(
                inView.moveWordLeft(
                  position,
                  type,
                  hasMulticursor: hasMulticursor,
                ),
              ),
            describePosition(inView.moveWordRight(position, type)),
          ],
          describePosition(
            inView.moveWordPartLeft(position, hasMulticursor: false),
          ),
          describePosition(inView.moveWordPartRight(position)),
          for (final inSelectionMode in const [false, true])
            describeState(
              inView.word(cursor, position, inSelectionMode: inSelectionMode),
            ),
        ]);
      }
      return result;
    } finally {
      WordCharacterClassifier.createSegmenter = previous;
      model.dispose();
    }
  }
}

/// Replaces both ends of a range, one of them tracked, and follows a selection.
class _BothEndsCommand(
  final Range _range,
  final String _text,
  final Selection _selection,
  final bool? _trackPreviousOnEmpty,
) implements ICommand {
  late String _id;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    builder
      ..addEditOperation(Range.fromPositions(_range.startPosition), _text)
      ..addTrackedEditOperation(Range.fromPositions(_range.endPosition), '-');
    _id = builder.trackSelection(
      _selection,
      trackPreviousOnEmpty: _trackPreviousOnEmpty,
    );
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final edits = helper.inverseEditOperations;
    return _trackPreviousOnEmpty ?? true
        ? helper.getTrackedSelection(_id)
        : Selection.fromPositions(
            edits.first.range.startPosition,
            edits.last.range.endPosition,
          );
  }
}

/// Covers `cursorDeleteOperations.ts`, `replaceCommand.ts` and the class
/// `CommandExecutor` of `cursor.ts`.
class CursorDeleteScenario extends Scenario {
  const CursorDeleteScenario();

  @override
  String get name => 'cursorDelete';

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(3) == 0 ? 30 : 12, const [
      ..._words,
      '\ud83d',
      '\ude00',
    ]),
    'tabSize': 1 + rng.below(8),
    'indentSize': rng.below(2) == 0 ? null : 1 + rng.below(8),
    'pairs': [
      for (final (open, close) in _pairs)
        if (rng.below(4) > 0) [open, close],
    ],
    'options': {
      'autoClosingDelete': _name(rng, EditorAutoClosingEditStrategy.values),
      'autoClosingBrackets': _name(rng, EditorAutoClosingStrategy.values),
      'autoClosingQuotes': _name(rng, EditorAutoClosingStrategy.values),
      'useTabStops': rng.below(3) > 0,
      'stickyTabStops': rng.below(4) == 0,
      'trimWhitespaceOnDelete': rng.below(2) == 0,
      'emptySelectionClipboard': rng.below(4) > 0,
    },
    'operation': rng.below(6),
    'offsets': [
      for (var i = 2 * (1 + rng.below(rng.below(2) == 0 ? 1 : 6)); i > 0; i--)
        rng.below(1 << 20),
    ],
    'near': rng.below(2) == 0 ? 0 : 1 + rng.below(10),
    // Many cursors that select nothing, or many in pairs
    'empty': rng.below(3),
    'closed': rng.below(8),
    // One for each cursor, twice
    'commands': [
      for (var i = 0; i < 12; i++)
        {
          'kind': rng.below(9),
          'insert': rng.below(4) == 0 ? '\n  ' : _text(rng, 3),
          'flag': rng.below(2) == 0,
          'track': [null, true, false][rng.below(3)],
          'delta': [-rng.below(2), -rng.below(2)],
        },
    ],
  };

  static String _name(Rng rng, List<Enum> values) =>
      values[rng.below(values.length)].name;

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(
      LanguageConfiguration(
        autoClosingPairs: [
          for (final pair in input['pairs']! as List<Object?>)
            if (pair case [final String open, final String close])
              AutoClosingPairConditional(open: open, close: close),
        ],
      ),
    );
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize'] as int?,
    );
    final previous = errorHandler.unexpectedErrorHandler;
    // A command that fails, as the one that types over a selection with
    // nothing, is ignored.
    errorHandler.unexpectedErrorHandler = (_, _) {};
    try {
      final operations = DeleteOperations(
        CursorConfiguration(
          'plaintext',
          model.options,
          computeOptions(input['options']! as Map<String, Object?>),
          configurations,
        ),
        model,
      );
      final selections = _selections(model, input);
      final closed = input['closed']! as int;
      final type =
          EditOperationType.values[(input['operation']! as int) %
              EditOperationType.values.length];
      Object? describe(List<ICommand?> commands) => [
        for (final command in commands)
          command is ReplaceCommand
              ? [describeRange(command.range), command.text]
              : null,
      ];
      final right = operations.deleteRight(type, selections);
      final left = operations.deleteLeft(type, selections, [
        for (final (i, selection) in selections.indexed)
          if (closed & (1 << i % 3) == 0)
            Range.fromPositions(selection.position),
      ]);
      final cut = operations.cut(mergeOverlapping(selections));

      final executed = <Object?>[];
      var before = selections;
      final commands = (input['commands']! as List<Object?>)
          .cast<Map<String, Object?>>();
      for (final round in [commands.sublist(0, 6), commands.sublist(6)]) {
        // The controller makes them valid too.
        before = [
          for (final selection in before)
            Selection.fromRange(
              model.validateRange(selection),
              selection.direction,
            ),
        ];
        final List<Selection>? after;
        try {
          after = executeCommands(model, before, [
            for (final (i, selection) in before.indexed)
              _createCommand(round[i], selection, before.last),
          ]);
        } on ArgumentError {
          // The edits overlap only when the model has moved them out of the
          // middle of a surrogate pair.
          executed.add('overlapping');
          break;
        }
        executed.add([
          after?.map(describeSelection).toList(),
          model.getValue(),
        ]);
        if (after == null || after.isEmpty) break;
        before = after;
      }

      return [
        [right.shouldPushStackElementBefore, describe(right.commands)],
        [left.shouldPushStackElementBefore, describe(left.commands)],
        [
          cut.type.index,
          cut.shouldPushStackElementBefore,
          cut.shouldPushStackElementAfter,
          describe(cut.commands),
        ],
        executed,
        // Nothing is tracked any more. Upstream leaves it there after an error.
        if (executed.last != 'overlapping') model.getAllDecorations().length,
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
      model.dispose();
    }
  }

  static ICommand? _createCommand(
    Map<String, Object?> input,
    Selection range,
    Selection other,
  ) {
    final [lineDelta, columnDelta] = (input['delta']! as List<Object?>)
        .cast<int>();
    final text = input['insert']! as String;
    final flag = input['flag']! as bool;
    return switch (input['kind']! as int) {
      0 => ReplaceCommand(range, text, insertsAutoWhitespace: flag),
      1 => ReplaceOvertypeCommand(range, text, insertsAutoWhitespace: flag),
      2 => ReplaceCommandThatSelectsText(range, text),
      3 => ReplaceCommandWithoutChangingPosition(
        range,
        text,
        insertsAutoWhitespace: flag,
      ),
      4 => ReplaceCommandWithOffsetCursorState(
        range,
        text,
        lineNumberDeltaOffset: lineDelta,
        columnDeltaOffset: columnDelta,
        insertsAutoWhitespace: flag,
      ),
      5 => ReplaceOvertypeCommandOnCompositionEnd(range),
      6 => ReplaceCommandThatPreservesSelection(
        range,
        text,
        other,
        forceMoveMarkers: flag,
      ),
      7 => _BothEndsCommand(range, text, other, input['track'] as bool?),
      _ => null,
    };
  }

  static List<Selection> _selections(
    TextModel model,
    Map<String, Object?> input,
  ) {
    final offsets = (input['offsets']! as List<Object?>).cast<int>();
    final near = input['near']! as int;
    final empty = input['empty']! as int;
    final length = model.getValueLength();
    final start = offsets.first % (length + 1);
    // Behind the opening characters of pairs
    final text = model.getValue();
    final inPairs = [
      for (final match in RegExp(r'''\(\)|\{\}|""|'{2}''').allMatches(text))
        match.start + 1,
    ];
    Position at(int i) => model.getPositionAt(
      empty == 2 && inPairs.isNotEmpty
          ? inPairs[offsets[i] % inPairs.length]
          : near == 0
          ? offsets[i] % (length + 1)
          : math.min(length, start + offsets[i] % near),
    );
    return [
      for (var i = 0; i < offsets.length; i += 2)
        Selection.fromPositions(
          at(i),
          empty > 0 || offsets[i + 1] % 3 == 0 ? at(i) : at(i + 1),
        ),
    ];
  }
}
