import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursor_typing.dart';
import 'cursors.dart';
import 'indentation.dart';

/// Covers the controller of `cursor.ts` and the commands of `coreCommands.ts`
/// that type and delete: what a user does one after the other, in a text with
/// two languages whose lines wrap in the view, with changes from outside in
/// between.
///
/// It compares the events for the view and for others, the cursors in the text
/// and in the view, the closing characters that the editor has typed, the text
/// and the reasons of its changes.
class CursorControllerScenario extends Scenario {
  const CursorControllerScenario();

  @override
  String get name => 'cursorController';

  static const _fragments = [
    ...['foo', 'x', ' ', '  ', '\t', '()', '{}', '""', '(', ')', '{', '}'],
    ...['"', "'", '/*', '*/', '//', 'if (x)', 'begin', 'end', r'\', 'return x'],
    ...['tiếng', 'e\u0301', '漢', '😀', 'שלום', '\ud83d', '\ude00'],
  ];

  /// What the keyboard types, one text for each key.
  static const _keys = [
    ...[
      ['('],
      ['(', ')'],
      ['(', 'x', ')'],
      ['"'],
      ['"', '"'],
      ['{', '\n'],
      ['{', '\n', 'x', '\n', '}'],
    ],
    ...[
      ['\n'],
      [' '],
      ['x'],
      ['x', ' ', 'y'],
      ['begi', 'n'],
      ['/', '*', '*', '\n'],
    ],
    ...[
      ['😀'],
      ['ab(c)'],
      ['é'],
      ['e\u0301x'],
      ['\ud83d'],
      ['\ude00x'],
      ['\r'],
      ['a\r\nb'],
      ['}'],
      [')'],
    ],
  ];

  static const _compositions = [
    ['t', 'ti', 'tie', 'tiê', 'tiên', 'tiêng', 'tiếng'],
    ['a', 'a\u0302', 'a\u0302\u0301'],
    ['u', 'ư', 'ươ'],
    ['k', 'か', 'かn', 'かん', '漢'],
    ['´', "'"],
    ['¨', '"'],
    ['x', '('],
    ['x', ''],
    ['('],
  ];

  static const _commands = [
    ...['deleteLeft', 'deleteLeft', 'deleteLeft', 'deleteRight', 'deleteRight'],
    ...['undo', 'undo', 'undo', 'redo', 'redo', 'tab', 'outdent'],
    ...['lineBreakInsert', 'cursorLeft', 'cursorRight', 'cursorRight'],
    ...['cursorUp', 'cursorDown', 'cursorLeftSelect', 'cursorRightSelect'],
    ...['cursorDownSelect', 'cursorHome', 'cursorEnd', 'cursorBottom'],
    ...['cursorColumnSelectRight', 'cursorColumnSelectDown'],
    ...['cursorColumnSelectLeft', 'cursorHomeSelect'],
  ];

  @override
  Object? generate(Rng rng) {
    T pick<T>(List<T> list) => list[rng.below(list.length)];
    bool flag() => rng.below(2) == 0;
    String text(int max) =>
        [for (var i = rng.below(max + 1); i > 0; i--) pick(_fragments)].join();
    String line() => pick(const ['', '', '  ', '    ', '\t']) + text(4);
    List<int> offsets() => [
      for (var i = flag() ? 1 : 1 + rng.below(4); i > 0; i--) ...[
        rng.below(200),
        rng.below(200),
      ],
    ];
    Map<String, Object?> options() => {
      if (rng.below(8) == 0) 'readOnly': flag(),
      if (rng.below(4) == 0) 'multiCursorLimit': 1 + rng.below(3),
      if (rng.below(6) == 0) 'multiCursorMergeOverlapping': flag(),
      if (flag())
        'autoClosingDelete': pick(EditorAutoClosingEditStrategy.values).name,
      if (flag())
        'autoClosingOvertype': pick(EditorAutoClosingEditStrategy.values).name,
      if (rng.below(4) == 0)
        'autoClosingBrackets': pick(EditorAutoClosingStrategy.values).name,
      if (rng.below(4) == 0)
        'autoIndent': pick(EditorAutoIndentStrategy.values).name,
      if (rng.below(4) == 0)
        'multiCursorPaste': pick(MultiCursorPaste.values).name,
      if (rng.below(4) == 0) 'useTabStops': flag(),
      if (rng.below(4) == 0) 'emptySelectionClipboard': flag(),
      if (rng.below(4) == 0) 'stickyTabStops': flag(),
      if (rng.below(4) == 0) 'trimWhitespaceOnDelete': flag(),
      if (rng.below(4) == 0) 'overtypeOnPaste': flag(),
      if (rng.below(4) == 0)
        'autoSurround': pick(EditorAutoSurroundStrategy.values).name,
      if (rng.below(4) == 0)
        'autoClosingQuotes': pick(EditorAutoClosingStrategy.values).name,
      if (rng.below(4) == 0)
        'autoClosingComments': pick(EditorAutoClosingStrategy.values).name,
    };
    int width() => rng.below(3) > 0 ? 1000 : 1 + rng.below(12);
    Object? step() => switch (rng.below(37)) {
      0 => [
        'paste',
        ...pick(const [
          ['x', false],
          ['x\n', true],
          ['x\ny', false],
          ['x\r\ny\r\n', true],
          // Not as a block, which upstream fails to paste over a selection.
          ['', true],
        ]),
        pick(const [
          null,
          ['1', '2'],
          ['1', '2\n', '3'],
        ]),
        false,
      ],
      1 when flag() => [
        'paste',
        pick(const ['x', 'x\ny', 'x\r\ny\r\n', 'a b\nc\nd', 'ab\n\nc']),
        false,
        null,
        true,
      ],
      1 => ['cut'],
      2 || 3 => [
        'compose',
        pick(_compositions),
        // Whether the last step deletes something or only moves the cursor
        rng.below(8),
        rng.below(6) > 0 ? 'keyboard' : 'api',
      ],
      4 => [
        'replace',
        pick(const ['y', '', '((']),
        rng.below(5),
        rng.below(5),
        rng.below(5) - 2,
        // Whether the port is also told what stands there. Upstream only counts.
        rng.below(2) == 0,
      ],
      5 || 6 || 7 => ['move', offsets()],
      8 => [
        'type',
        'api',
        pick(const [
          ['('],
          ['ab', 'c'],
          ['\n'],
          ['x', ' ', ''],
        ]),
      ],
      9 => [
        'commands',
        pick(const ['', 'z', 'z\nz']),
        flag(),
      ],
      10 => [
        'first',
        pick(const ['', 'z', 'z\nz']),
      ],
      11 || 12 => [
        'edits',
        pick(const ['snippet', 'suggest', 'other']),
        pick(const [
          ...['foo()', 'foo("")', '()', ')', '(])', 'x\n()', 'a', '', "''"],
          ...["f('')b", '(', '[(]'],
        ]),
        flag(),
      ],
      13 || 14 => ['outside', rng.below(200), rng.below(200), text(2), flag()],
      15 => rng.below(3) == 0 ? ['setValue', '${line()}\n${line()}'] : ['save'],
      16 => ['focus', rng.below(3) > 0],
      17 => ['restore'],
      18 => ['options', options()],
      19 => ['wrap', width()],
      20 => ['inject', rng.below(200)],
      21 => [
        'reveal',
        flag(),
        rng.below(7),
        flag(),
        rng.below(2),
        // Whether all cursors are meant
        flag(),
      ],
      32 || 33 => [
        'nested',
        pick(const ['type', 'edits', 'outside', 'move', 'undo']),
        pick(const ['(', 'q', '\n', '{}']),
      ],
      34 => [
        'ranges',
        pick(const ['snippet', 'suggest', 'other']),
        [
          for (var i = 1 + rng.below(4); i > 0; i--) ...[
            rng.below(200),
            rng.below(200),
          ],
        ],
        pick(const ['f()', 'g("")', '', 'x', null, '[]']),
        flag(),
      ],
      35 => ['start'],
      36 => [
        'end',
        pick(const ['keyboard', 'api']),
      ],
      22 || 23 || 24 || 25 => ['type', 'keyboard', pick(_keys)],
      _ => ['command', pick(_commands)],
    };
    return {
      'lines': [for (var i = 1 + rng.below(6); i > 0; i--) line()],
      'languages': [
        for (var i = 0; i < 2; i++) rng.below(8) < 7 ? rng.below(2) : 2 + i,
      ],
      'eol': pick(const ['\n', '\n', '\r\n']),
      'tabSize': 1 + rng.below(5),
      'indentSize': 1 + rng.below(5),
      'insertSpaces': flag(),
      'overtypes': rng.below(6) == 0,
      'options': options(),
      'width': width(),
      'indent': rng.below(3),
      // Whether the editor has the time to make all tokens between two steps
      'rests': rng.below(4) > 0,
      'steps': [
        ['move', offsets()],
        for (var i = 1 + rng.below(16); i > 0; i--) step(),
      ],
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
    // A command that fails is ignored, as the application does.
    errorHandler.unexpectedErrorHandler = (_, _) {};
    globalInputMode.mode = input['overtypes']! as bool ? .overtype : .insert;
    final editor = _Editor(input);
    try {
      return editor.run();
    } finally {
      editor.dispose();
      globalInputMode.mode = .insert;
      errorHandler.unexpectedErrorHandler = previous;
      registration.dispose();
    }
  }
}

final _registry = EditorCommandRegistry([
  ...CoreNavigationCommands.all,
  ...CoreEditingCommands.all,
]);

/// As much of the view model and of the editor as the cursors need.
class _Editor(final Map<String, Object?> _input)
    implements ICommandEditor, IViewModel {
  late final _service = TwoLanguages([
    for (final index in _input['languages']! as List<Object?>)
      typingLanguages[index! as int],
  ]);
  late final TextModel model = createModel(
    (_input['lines']! as List<Object?>).join(_input['eol']! as String),
    _service,
    tabSize: _input['tabSize']! as int,
    indentSize: _input['indentSize']! as int,
    insertSpaces: _input['insertSpaces']! as bool,
    languages: TwoLanguages.names,
  );
  late Map<String, Object?> _settings =
      _input['options']! as Map<String, Object?>;
  late ComputedEditorOptions _options = computeOptions(_settings);
  late CursorConfiguration _config = _createConfiguration();
  late final _cursors = CursorsController(model, viewModel, viewModel, _config);

  @override
  late final _View viewModel = _View(this, _input);

  /// What a listener of the text does at the next change.
  void Function()? _nested;
  late List<Selection> _saved = _cursors.selections;
  List<String> _injected = const [];
  ViewModelEventsCollector? _collector;
  List<Object?> _log = [];

  this {
    _cursors.hasFocus = true;
    _saved = _cursors.selections;
    model
      ..registerViewModel(this)
      ..onDidChangeContent.listen((event) {
        _log.add([
          'text',
          for (final reason in event.detailedReasons) reason.toKey(3),
        ]);
        final nested = _nested;
        _nested = null;
        nested?.call();
      });
  }

  void dispose() {
    _cursors.dispose();
    model.dispose();
  }

  CursorConfiguration _createConfiguration() => CursorConfiguration(
    TwoLanguages.names.first,
    model.options,
    _options,
    _service,
  );

  T _collect<T>(T Function(ViewModelEventsCollector events) callback) {
    if (_collector case final collector?) return callback(collector);
    final collector = _collector = ViewModelEventsCollector();
    try {
      return callback(collector);
    } finally {
      _collector = null;
      _log
        ..addAll(collector.viewEvents.map(_describeViewEvent))
        ..addAll(collector.outgoingEvents.map(_describeOutgoingEvent));
    }
  }

  void _edit(void Function(ViewModelEventsCollector events) callback) =>
      _collect(
        _config.readOnly
            ? (events) =>
                  events.emitOutgoingEvent(const ReadOnlyEditAttemptEvent())
            : callback,
      );

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    if (event is ModelInjectedTextChangedEvent) {
      // Unlike for a text, nobody tells the cursors that the lines are others.
      _updateView();
      return;
    }
    _updateView();
    _collect(_cursors.onLineMappingChanged);
  }

  late int _width = _input['width']! as int;

  /// Injected text makes the lines of the view shorter.
  void _updateView() => viewModel
    ..width = model.getInjectedTextDecorations().isEmpty
        ? _width
        : _width % 12 + 1
    ..update();

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _collect((events) => _cursors.onModelContentChanged(events, event));

  @override
  void pushUndoStop() {
    if (!_config.readOnly) model.pushStackElement();
  }

  @override
  void executeCommands(String source, List<ICommand?> commands) =>
      _edit((events) => _cursors.executeCommands(events, commands, source));

  @override
  void announce(String message) {}

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) => throw UnimplementedError();

  @override
  LanguageFeatures get languageFeatures => throw UnimplementedError();

  @override
  Object? getSetting(String name) => null;

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      throw UnimplementedError();

  @override
  IQuickInputService? get quickInput => null;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;

  Object? run() => [
    for (final step in _input['steps']! as List<Object?>)
      _runStep(step! as List<Object?>),
  ];

  Object? _runStep(List<Object?> step) {
    _log = [];
    if (_input['rests']! as bool) {
      model.tokenization.forceTokenization(model.lineCount);
    }
    var failed = false;
    try {
      _step(step);
    } catch (_) {
      // Edits that overlap, as those of selections that do
      failed = true;
    }
    final data = _cursors.cursorColumnSelectData;
    return [
      failed,
      _log,
      model.getValue(),
      [
        for (final state in _cursors.cursorStates)
          [describeState(state.modelState), describeState(state.viewState)],
      ],
      _cursors.lastAddedCursorIndex,
      _cursors.prevEditOperationType.index,
      [for (final range in _cursors.autoClosedCharacters) '$range'],
      [
        data.isReal,
        data.fromViewLineNumber,
        data.fromViewVisualColumn,
        data.toViewLineNumber,
        data.toViewVisualColumn,
      ],
    ];
  }

  List<Selection> _selectionsAt(List<Object?> offsets) {
    final length = model.getValueLength();
    Position at(int i) => model.validatePosition(
      model.getPositionAt((offsets[i]! as int) % (length + 1)),
    );
    return [
      for (var i = 0; i < offsets.length; i += 2)
        Selection.fromPositions(
          at(i),
          (offsets[i + 1]! as int) % 3 > 0 ? at(i) : at(i + 1),
        ),
    ];
  }

  void _step(List<Object?> step) {
    switch (step) {
      case ['type', final String source, final List<Object?> texts]:
        for (final text in texts) {
          _edit((events) => _cursors.type(events, text! as String, source));
        }
      case [
        'paste',
        final String text,
        final bool pasteOnNewLine,
        final List<Object?>? multicursorText,
        final bool isBlock,
      ]:
        _edit(
          (events) => _cursors.paste(
            events,
            text,
            kKeyboardSource,
            pasteOnNewLine: pasteOnNewLine,
            multicursorText: multicursorText?.cast(),
            isBlock: isBlock,
          ),
        );
      case ['cut']:
        void merge() => _collect(
          (events) => _cursors.setSelections(
            events,
            kProgramSource,
            mergeOverlapping(_cursors.selections),
            .explicit,
          ),
        );
        bool overlap() =>
            mergeOverlapping(_cursors.selections).length <
            _cursors.selections.length;

        // Also when the option is on again: only the next change of the cursors
        // merges them.
        if (_settings['multiCursorMergeOverlapping'] == false || overlap()) {
          merge();
        }
        // A selection that ran backward begins one character earlier now when half
        // of a surrogate pair is before it.
        if (overlap()) merge();
        _edit((events) => _cursors.cut(events, kKeyboardSource));
      case [
        'compose',
        final List<Object?> texts,
        final int moves,
        final String source,
      ]:
        _compose(texts.cast(), moves, source);
      case [
        'replace',
        final String text,
        final int before,
        final int after,
        final int delta,
        final bool isNamed,
      ]:
        _replace(text, before, after, delta, isNamed: isNamed);
      case ['move', final List<Object?> offsets]:
        _collect(
          (events) => _cursors.setSelections(
            events,
            kProgramSource,
            _selectionsAt(offsets),
            .explicit,
          ),
        );
      case ['command', final String id]:
        _registry.execute(id, this, null, kKeyboardSource);
      case ['commands', final String text, final bool skips]:
        executeCommands(kProgramSource, [
          for (final (i, selection) in _cursors.selections.indexed)
            skips && i.isOdd ? null : ReplaceCommand(selection, text),
        ]);
      case ['first', final String text]:
        final command = ReplaceCommand(_cursors.selections.first, text);
        _edit(
          (events) => _cursors.executeCommand(events, command, kProgramSource),
        );
      case [
        'edits',
        final String source,
        final String text,
        final bool computes,
      ]:
        _executeEdits(source, _cursors.selections, text, computes: computes);
      case [
        'ranges',
        final String source,
        final List<Object?> offsets,
        final String? text,
        final bool computes,
      ]:
        _executeEdits(source, _selectionsAt(offsets), text, computes: computes);
      case ['nested', final String kind, final String text]:
        _nested = () => _runNested(kind, text);
      case ['start']:
        _edit((_) => _cursors.startComposition());
      case ['end', final String source]:
        _edit((events) => _cursors.endComposition(events, source));
      case [
        'outside',
        final int start,
        final int end,
        final String text,
        final bool canUndo,
      ]:
        final Range range = _selectionsAt([start, end]).first;
        final edits = [SingleEditOperation(range: range, text: text)];
        if (canUndo) {
          model.pushEditOperations(null, edits, null);
        } else {
          model.applyEdits(edits);
        }
      case ['setValue', final String text]:
        model.setValue(text);
      case ['focus', final bool hasFocus]:
        _cursors.hasFocus = hasFocus;
      case ['save']:
        _saved = _cursors.selections;
      case ['restore']:
        _collect((events) => _cursors.restoreSelections(events, _saved));
      case ['options', final Map<String, Object?> settings]:
        _settings = {..._settings, ...settings};
        _options = computeOptions(_settings);
        _cursors.updateConfiguration(_config = _createConfiguration());
      case ['wrap', final int width]:
        _width = width;
        _updateView();
        _collect(_cursors.onLineMappingChanged);
      case ['inject', final int offset]:
        final position = _selectionsAt([offset, 1]).first.position;
        _injected = model.deltaDecorations(_injected, [
          if (_injected.isEmpty)
            ModelDeltaDecoration(
              range: .fromPositions(position),
              options: _injectedText,
            ),
        ]);
      case [
        'reveal',
        final bool isMinimal,
        final int verticalType,
        final bool revealsHorizontally,
        final int scrollType,
        final bool all,
      ]:
        _collect(
          (events) => (all ? _cursors.revealAll : _cursors.revealPrimary)(
            events,
            kProgramSource,
            isMinimal: isMinimal,
            verticalType: VerticalRevealType.values[verticalType],
            revealsHorizontally: revealsHorizontally,
            scrollType: ScrollType.values[scrollType],
          ),
        );
      default:
        throw UnimplementedError('$step');
    }
  }

  static final _injectedText = ModelDecorationOptions(
    description: 'injected',
    showIfCollapsed: true,
    after: const InjectedTextOptions(content: 'text'),
  );

  void _executeEdits(
    String source,
    List<Range> ranges,
    String? text, {
    required bool computes,
  }) => _edit(
    (events) => _cursors.executeEdits(
      events,
      source,
      [
        for (final range in ranges)
          SingleEditOperation(range: range, text: text),
      ],
      (undoEdits) => computes
          ? [
              for (final edit in undoEdits)
                .fromPositions(edit.range.endPosition),
            ]
          : null,
      .unknown(name: source),
    ),
  );

  void _runNested(String kind, String text) {
    const start = Range(1, 1, 1, 1);
    switch (kind) {
      case 'type':
        _edit((events) => _cursors.type(events, text, kKeyboardSource));
      case 'edits':
        _executeEdits('nested', const [start], text, computes: true);
      case 'outside':
        model.applyEdits([SingleEditOperation(range: start, text: text)]);
      case 'move':
        _collect(
          (events) => _cursors.setSelections(events, kProgramSource, const [
            Selection(1, 1, 1, 1),
          ], .explicit),
        );
      case 'undo':
        // With more than one, upstream has not yet left out the cursors of the
        // commands that lose, and a later redo brings them back.
        if (_cursors.selections.length == 1) model.undo();
      default:
        throw UnimplementedError(kind);
    }
  }

  /// The text that is replaced can only be named for a single cursor. At others
  /// the port leaves other text alone, see port/notes/input.md.
  ReplacedText? _nameReplaced(int before, int after) {
    if (_cursors.selections case [final selection]) {
      if (before == 0 && after == 0) {
        return ReplacedText(
          selected: model.getValueInRange(selection, .lf),
          otherwise: '?',
        );
      }
      final Position(:lineNumber, :column) = selection.position;
      // Null if an end is within a character, of which the model gives no half.
      String? read(int start, int end) {
        final text = model.getValueInRange(
          Range(lineNumber, start, lineNumber, end),
        );
        return text.length == end - start ? text : null;
      }

      final textBefore = read(math.max(1, column - before), column);
      final textAfter = read(
        column,
        math.min(model.getLineMaxColumn(lineNumber), column + after),
      );
      // Beyond the ends of a line there is nothing to name.
      if (textBefore != null &&
          textAfter != null &&
          (textBefore.isNotEmpty || textAfter.isNotEmpty)) {
        return ReplacedText(
          before: textBefore,
          after: textAfter,
          otherwise: '?',
        );
      }
    }
    return null;
  }

  void _replace(
    String text,
    int before,
    int after,
    int delta, {
    bool isNamed = false,
  }) => _edit(
    (events) => _cursors.compositionType(
      events,
      text,
      kKeyboardSource,
      replacePrevCharCount: before,
      replaceNextCharCount: after,
      positionDelta: delta,
      replaced: isNamed ? _nameReplaced(before, after) : null,
    ),
  );

  void _compose(List<String> texts, int moves, String source) {
    _edit((_) => _cursors.startComposition());
    _edit((events) => _cursors.type(events, texts.first, kKeyboardSource));
    for (var i = 1; i < texts.length; i++) {
      _replace(texts[i], texts[i - 1].length, 0, 0);
    }
    // Only the cursor moves, or a character behind it goes as well.
    if (moves < 2) _replace('', 0, moves, -1);
    _edit((events) => _cursors.endComposition(events, source));
  }

  static Object? _describeViewEvent(ViewEvent event) => switch (event) {
    ViewCursorStateChangedEvent() => [
      'cursors',
      event.selections.map(describeSelection).toList(),
      event.modelSelections.map(describeSelection).toList(),
      event.reason.index,
    ],
    ViewRevealEvent() => [
      'reveal',
      event.source,
      event.isMinimal,
      event is ViewRevealRangeRequestEvent ? '${event.range}' : null,
      event is ViewRevealSelectionsRequestEvent
          ? event.selections.map(describeSelection).toList()
          : null,
      event.verticalType.index,
      event.revealsHorizontally,
      event.scrollType.index,
    ],
    _ => throw StateError('The cursors do not send $event'),
  };

  static Object? _describeOutgoingEvent(OutgoingViewModelEvent event) =>
      switch (event) {
        CursorStateChangedEvent() => [
          'changed',
          event.oldSelections?.map(describeSelection).toList(),
          event.selections.map(describeSelection).toList(),
          event.oldModelVersionId,
          event.modelVersionId,
          event.source,
          event.reason.index,
          event.reachedMaxCursorCount,
        ],
        ReadOnlyEditAttemptEvent() => ['readOnly'],
        _ => throw StateError('The cursors do not send $event'),
      };
}

/// What the commands see of the editor.
class _View(final _Editor _editor, Map<String, Object?> input)
    extends WrappedView
    implements ICursorViewModel {
  this : super(_editor.model, input['width']! as int, input['indent']! as int);

  CursorsController get _cursors => _editor._cursors;

  @override
  ITextModel get model => _editor.model;

  @override
  CursorConfiguration get cursorConfig => _editor._config;

  @override
  bool get isDisposed => false;

  @override
  ICoordinatesConverter get coordinatesConverter => this;

  @override
  T getEditorOption<T>(EditorOption<T> option) => _editor._options.get(option);

  @override
  List<Selection> get selections => _cursors.selections;

  @override
  List<CursorState> get cursorStates => _cursors.cursorStates;

  @override
  CursorState get primaryCursorState => _cursors.primaryCursorState;

  @override
  int get lastAddedCursorIndex => _cursors.lastAddedCursorIndex;

  @override
  ColumnSelectData get cursorColumnSelectData =>
      _cursors.cursorColumnSelectData;

  @override
  set cursorColumnSelectData(ColumnSelectData data) =>
      _cursors.cursorColumnSelectData = data;

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) => _editor._collect(
    (events) => _cursors.setStates(events, source, reason, states),
  );

  @override
  Range get completelyVisibleViewRange =>
      Range(1, 1, lineCount, getLineMaxColumn(lineCount));

  @override
  List<Range> get hiddenAreas => const [];

  @override
  EditorTextDirection getTextDirection(int lineNumber) => .ltr;

  @override
  List<Range> get cursorAutoClosedCharacters => _cursors.autoClosedCharacters;

  @override
  EditOperationType get prevEditOperationType => _cursors.prevEditOperationType;

  @override
  set prevEditOperationType(EditOperationType type) =>
      _cursors.prevEditOperationType = type;

  @override
  void revealPosition(Position position, {bool smooth = false}) {}

  @override
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) => _editor._collect(
    (events) => _cursors.revealAll(
      events,
      source,
      isMinimal: minimally,
      revealsHorizontally: horizontally,
    ),
  );

  @override
  void revealPrimaryCursor(String source, {required bool horizontally}) =>
      throw UnsupportedError('No command here needs it');

  @override
  void revealTopMostCursor(String source) =>
      _editor._log.add(['top', '${_cursors.topMostViewPosition}']);

  @override
  void revealBottomMostCursor(String source) =>
      _editor._log.add(['bottom', '${_cursors.bottomMostViewPosition}']);

  // Only the commands that scroll need these. The scenario scrollCommands has
  // them, with a real view model.

  @override
  Never get viewLayout => throw UnsupportedError('It does not scroll');

  @override
  Never getCompletelyVisibleViewRangeAtScrollTop(num scrollTop) => viewLayout;

  @override
  Never getViewRangeWithCursorPadding(Range viewRange) => viewLayout;

  @override
  Never revealRange(
    String source,
    Range viewRange, {
    VerticalRevealType verticalType = .simple,
    bool horizontally = true,
    ScrollType scrollType = .smooth,
  }) => viewLayout;
}
