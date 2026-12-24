import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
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

/// Runs a command without the undo stack, as `cursor.ts` does for one cursor.
class _Execution(final TextModel _model)
    implements IEditOperationBuilder, ICursorStateComputerData {
  final edits = <(Range, String, bool)>[];
  final _selections = <String>[];
  final _directions = <SelectionDirection>[];

  @override
  List<ValidEditOperation> inverseEditOperations = const [];

  @override
  void addEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => edits.add((range, text ?? '', forceMoveMarkers));

  @override
  void addTrackedEditOperation(
    Range range,
    String? text, {
    bool forceMoveMarkers = false,
  }) => edits.add((range, text ?? '', forceMoveMarkers));

  @override
  String trackSelection(Selection selection, {bool? trackPreviousOnEmpty}) {
    _selections.add(
      _model.setTrackedRange(null, selection, .neverGrowsWhenTypingAtEdges)!,
    );
    _directions.add(selection.direction);
    return '${_selections.length - 1}';
  }

  @override
  Selection getTrackedSelection(String id) {
    final i = int.parse(id);
    return Selection.fromRange(
      _model.getTrackedRange(_selections[i])!,
      _directions[i],
    );
  }

  Object? run(ICommand command) {
    command.getEditOperations(_model, this);
    inverseEditOperations = _model.applyEdits([
      for (final (range, text, forceMoveMarkers) in edits)
        SingleEditOperation(
          range: range,
          text: text,
          forceMoveMarkers: forceMoveMarkers,
        ),
    ], computeUndoEdits: true)!;
    return [
      [
        for (final (range, text, forceMoveMarkers) in edits)
          [describeRange(range), text, forceMoveMarkers],
      ],
      command.insertsAutoWhitespace,
      _model.getValue(),
      describeSelection(command.computeCursorState(_model, this)),
    ];
  }
}

/// Covers `cursorDeleteOperations.ts` and `replaceCommand.ts`.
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
    'command': rng.below(7),
    'insert': _text(rng, 3),
    'flag': rng.below(2) == 0,
    'delta': [-rng.below(2), -rng.below(2)],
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
      final cut = operations.cut(selections);

      final [lineDelta, columnDelta] = (input['delta']! as List<Object?>)
          .cast<int>();
      final range = selections.first;
      final text = input['insert']! as String;
      final flag = input['flag']! as bool;
      final command = switch (input['command']! as int) {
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
        _ => ReplaceCommandThatPreservesSelection(
          range,
          text,
          selections.last,
          forceMoveMarkers: flag,
        ),
      };
      return [
        [right.shouldPushStackElementBefore, describe(right.commands)],
        [left.shouldPushStackElementBefore, describe(left.commands)],
        [
          cut.type.index,
          cut.shouldPushStackElementBefore,
          cut.shouldPushStackElementAfter,
          describe(cut.commands),
        ],
        _execute(model, command),
      ];
    } finally {
      model.dispose();
    }
  }

  static Object? _execute(TextModel model, ICommand command) {
    try {
      return _Execution(model).run(command);
    } on ArgumentError {
      // Nothing to type over a selection
      return 'negative';
    }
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
