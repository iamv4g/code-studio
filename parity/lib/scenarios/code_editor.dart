import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';

import '../cursor_setup.dart' show createFontInfo;
import '../scenario.dart';
import 'cursors.dart' show describeSelection;

/// Covers `codeEditorWidget.ts` without its view: two editors, which can show the
/// same text, get other texts, options, selections, edits and what a user types,
/// and come to their end. Two listeners each hear all of their events, others
/// hear the texts, and one of them does something itself.
class CodeEditorScenario extends Scenario {
  const CodeEditorScenario();

  @override
  String get name => 'codeEditor';

  @override
  Object? generate(Rng rng) => {
    'texts': [
      for (var i = 0; i < 3; i++)
        [
          for (
            // With more than 99 the numbers of the lines get wider.
            var lines = switch (rng.below(12)) {
              0 => 95 + rng.below(10),
              < 5 => 1 + rng.below(20),
              _ => 1 + rng.below(4),
            };
            lines > 0;
            lines--
          )
            ['', 'ab', '(a) bc', '\tab cd ef gh ij'][rng.below(4)],
        ].join('\n'),
    ],
    'settings': _settings(rng),
    'reactions': {
      if (rng.below(2) == 0)
        for (var i = 1 + rng.below(3); i > 0; i--)
          _events[rng.below(_events.length)]: _step(rng),
      // An edit within another one throws in upstream too.
      if (rng.below(4) == 0)
        'raw': _maybeOther(rng, switch (rng.below(5)) {
          0 => ['dispose'],
          1 => ['end'],
          2 => ['options', _settings(rng)],
          _ => ['text', rng.below(5) == 0 ? null : rng.below(3)],
        }),
    },
    'steps': [
      if (rng.below(8) != 0) ['text', 0],
      if (rng.below(3) == 0) ['other', 'text', rng.below(2)],
      for (var i = 2 + rng.below(12); i > 0; i--) _step(rng),
    ],
  };

  static const _events = [
    ...['willText', 'text', 'content', 'content', 'language', 'textOptions'],
    ...['decorations', 'options', 'cursor', 'cursor', 'scroll', 'contentSize'],
    ...['hidden', 'readOnly', 'focus', 'willType', 'didType', 'paste'],
    'composition',
  ];

  static Map<String, Object?> _settings(Rng rng) => {
    if (rng.below(4) == 0) 'readOnly': rng.below(2) == 0,
    if (rng.below(3) == 0) ...{
      'wordWrap': rng.below(2) == 0 ? 'off' : 'wordWrapColumn',
      'wordWrapColumn': 4 + rng.below(8),
    },
    if (rng.below(4) == 0) 'multiCursorLimit': 1 + rng.below(3),
    if (rng.below(4) == 0) 'scrollBeyondLastLine': rng.below(2) == 0,
    if (rng.below(3) == 0) 'lineNumbersMinChars': 1 + rng.below(2),
  };

  static List<int> _selection(Rng rng) => [
    for (var i = 0; i < 2; i++) ...[1 + rng.below(5), 1 + rng.below(6)],
  ];

  static List<int> _range(Rng rng) {
    final [line, column, endLine, endColumn] = _selection(rng);
    return line > endLine || line == endLine && column > endColumn
        ? [endLine, endColumn, line, column]
        : [line, column, endLine, endColumn];
  }

  static List<Object?> _maybeOther(Rng rng, List<Object?> step) => [
    if (rng.below(4) == 0) 'other',
    ...step,
  ];

  static List<Object?> _step(Rng rng) => _maybeOther(rng, _stepOfOne(rng));

  static List<Object?> _stepOfOne(Rng rng) => switch (rng.below(31)) {
    0 || 1 || 2 => ['text', rng.below(5) == 0 ? null : rng.below(3)],
    3 || 4 => ['options', _settings(rng)],
    5 => ['dispose'],
    6 || 7 || 8 => [
      'type',
      const ['a', '(', 'xy', '\n', '', 'x\ny\nz'][rng.below(6)],
    ],
    9 => [
      'paste',
      const ['p', 'p\nq', 'p\n'][rng.below(3)],
      rng.below(3) == 0,
    ],
    10 => ['cut'],
    11 => [
      'compose',
      const ['â', ''][rng.below(2)],
      rng.below(3),
    ],
    12 || 13 => [
      'select',
      [for (var i = 1 + rng.below(3); i > 0; i--) _selection(rng)],
    ],
    14 || 15 => [
      'edit',
      _range(rng),
      const ['', 'e', 'e\nf'][rng.below(3)],
      if (rng.below(2) == 0) _selection(rng) else null,
    ],
    16 => ['stop'],
    17 => ['unstop'],
    18 => ['undo'],
    19 => ['redo'],
    20 => ['language', rng.below(3) == 0 ? 'plaintext' : 'other'],
    21 => ['tabSize', 1 + rng.below(4)],
    22 => ['scroll', rng.below(300), rng.below(60)],
    23 => ['reveal', _range(rng)],
    24 => ['focus', rng.below(3) != 0],
    25 => rng.below(3) == 0 ? ['fold', 0, 0] : ['fold', 2, 2 + rng.below(3)],
    26 => ['decorate', if (rng.below(4) != 0) _range(rng) else null],
    27 => [
      const ['save', 'restore'][rng.below(2)],
    ],
    28 => ['top', rng.below(8) - 1, rng.below(8)],
    29 => [if (rng.below(3) == 0) 'end' else 'cut'],
    _ => [
      'move',
      {'select': rng.below(2) == 0},
    ],
  };

  @override
  Object? run(Object? input) => _Run(input! as Map<String, Object?>).run();
}

class _Font() extends FontMeasurements {
  this : super((_, _) => const []);

  @override
  FontInfo readFontInfo(BareFontInfo font) => createFontInfo(19);
}

class const _Theme() implements IThemeService {
  @override
  Event<IColorTheme> get onDidColorThemeChange => .none;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class const _Notifications(final List<Object?> _log)
    implements INotificationService {
  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => _log.add(['prompt', '$message']);

  /// An undo that begins within another one is refused with a message.
  @override
  void warn(String message) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _textOptions = TextModelCreationOptions(
  isForSimpleWidget: false,
  tabSize: 4,
  indentSize: IndentSize(4),
  insertSpaces: true,
  detectIndentation: false,
  defaultEol: .lf,
  trimAutoWhitespace: true,
  largeFileOptimizations: true,
  bracketPairColorizationOptions: (
    enabled: false,
    independentColorPoolPerBracketType: false,
  ),
);

/// Notices when a text tells its view models of two edits in the wrong order.
///
/// That happens when a listener edits while the text still tells of another edit:
/// the view models that have not heard of the first one hear of the second one
/// before it. Upstream does the same. From then on they can have lines that the
/// text does not have, and what they do with them is not compared. The step in
/// which it happens is part of the result, so that both sides have to agree on it.
///
/// This goes, and the rest of the input is compared, when the text lets all view
/// models follow an edit before it tells anybody: port/notes/model.md, "Open".
class _OrderOfEdits() implements IViewModel {
  /// Of the last edit that the view models followed, and that they told of.
  int _followed = 0, _told = 0;
  bool isWrong = false;

  /// Makes it the last one of [text], which hears whatever another one misses.
  void moveToEnd(ITextModel text) => text
    ..unregisterViewModel(this)
    ..registerViewModel(this);

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    if (event is InternalModelContentChangeEvent) {
      final versionId = event.contentChangedEvent.versionId;
      isWrong |= versionId < _followed;
      _followed = versionId;
    }
  }

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {
    if (event is InternalModelContentChangeEvent) {
      final versionId = event.contentChangedEvent.versionId;
      isWrong |= versionId < _told;
      _told = versionId;
    }
  }
}

class _Run(final Map<String, Object?> input) {
  final _store = DisposableStore();
  final List<Object?> _log = [];
  late final _services = _store.add(
    EditorServices(
      fontMeasurements: _store.add(_Font()),
      themes: const _Theme(),
      scheduleAtNextAnimationFrame: (_) => Disposable.none,
      notifications: _Notifications(_log),
    ),
  );
  late final _texts = [
    for (final text in input['texts']! as List<Object?>)
      _services.createText(
        text! as String,
        // Otherwise the brackets are looked for when `run` asks for the
        // decorations.
        options: _textOptions,
      ),
  ];
  late final _orders = [for (final _ in _texts) _OrderOfEdits()];
  late final _reactions = {...input['reactions']! as Map<String, Object?>};
  late final _editors = [for (var i = 0; i < 2; i++) _Editor(this, i)];

  int? _indexOf(ITextModel? text) => text == null ? null : _texts.indexOf(text);

  void _react(String name, _Editor editor) {
    if (_reactions.remove(name) case final List<Object?> reaction) {
      editor.run(reaction);
    }
  }

  Object? run() {
    // It is there for all scenarios, until it is disposed of.
    _store.add(
      _services.languages.registerLanguage(
        const LanguageExtensionPoint(id: 'other'),
      ),
    );
    // Whoever listens to the text itself hears of an edit in the middle of it.
    for (final text in _texts) {
      text.onDidChangeContent.listen((event) {
        _log.add(['raw', _indexOf(text), event.versionId]);
        _react('raw', _editors.first);
      });
    }
    final onError = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, stackTrace) =>
        _log.add(['error']);
    try {
      final results = <Object?>[];
      for (final step in input['steps']! as List<Object?>) {
        for (final (i, text) in _texts.indexed) {
          _orders[i].moveToEnd(text);
        }
        Object? result;
        try {
          result = _describe(step);
        } on Object {
          if (!_isOrderWrong) {
            rethrow;
          }
        }
        if (_isOrderWrong) {
          return results..add('told in the wrong order');
        }
        results.add(result);
      }
      return results;
    } finally {
      for (final editor in _editors) {
        editor.dispose();
      }
      for (final text in _texts) {
        if (!text.isDisposed) {
          text.dispose();
        }
      }
      _store.dispose();
      errorHandler.unexpectedErrorHandler = onError;
    }
  }

  bool get _isOrderWrong => _orders.any((order) => order.isWrong);

  Object? _describe(Object? step) {
    _log.clear();
    final result = _editors.first.run(step! as List<Object?>);
    return [
      result,
      [..._log],
      for (final editor in _editors) editor.describe(),
      [
        for (final text in _texts)
          text.isDisposed
              ? null
              : [
                  text.getValue(),
                  text.attachedEditorCount,
                  [
                    for (final decoration in text.getAllDecorations())
                      if (decoration.options.description == 'test')
                        '${decoration.range}',
                  ],
                ],
      ],
    ];
  }
}

class _Editor(final _Run _run, final int _number) {
  late final _editor = CodeEditor(
    _run._services,
    options: .fromJson(_run.input['settings']! as Map<String, Object?>),
  );
  final Map<ITextModel, EditorViewState> _states = {};
  List<String> _decorations = [];

  this {
    _editor.configuration.environment = const EditorEnvironment(
      width: 100,
      height: 100,
    );
    _listen(2 * _number);
    _listen(2 * _number + 1);
  }

  void dispose() => _editor.dispose();

  int? get _index => _editor.hasOpenText ? _run._indexOf(_editor.text) : null;

  Object? describe() => [
    _index,
    _editor.hasOpenText
        ? [
            _editor.selections.map(describeSelection).toList(),
            _editor.scrollTop,
            _editor.scrollLeft,
            [for (final range in _editor.visibleRanges) '$range'],
          ]
        : null,
  ];

  void _showAllLines() {
    if (!_editor.isDisposed) {
      _editor.viewModel.setHiddenAreas(const []);
    }
  }

  void _loseFocus(ITextModel text) {
    if (_editor.text == text && _editor.hasTextFocus) {
      _editor.viewModel.hasFocus = false;
    }
  }

  static Range _range(Object? json) {
    final [line, column, endLine, endColumn] = (json! as List).cast<int>();
    return Range(line, column, endLine, endColumn);
  }

  static Selection _selection(Object? json) {
    final [line, column, endLine, endColumn] = (json! as List).cast<int>();
    return Selection(line, column, endLine, endColumn);
  }

  Object? run(List<Object?> step) {
    if (step case ['other', ...final other]) {
      return _run._editors[1 - _number].run(other);
    }
    if (_editor.isDisposed) {
      return 'ended';
    }
    if (step case ['end']) {
      _editor.dispose();
      return null;
    }
    switch (step.first) {
      case 'options':
        _showAllLines();
      case 'tabSize':
        // Another editor can show the same text.
        for (final editor in _run._editors) {
          editor._showAllLines();
        }
    }
    switch (step) {
      case ['text', final int? index]:
        final text = index == null ? null : _run._texts[index];
        if (text != null && text.isDisposed) {
          return 'gone';
        }
        if (text == null && _editor.hasTextFocus) {
          _editor.viewModel.hasFocus = false;
        }
        _editor.setText(text);
        return null;
      case ['options', final Map<String, Object?> settings]:
        _editor.updateOptions(.fromJson(settings));
        return null;
    }
    if (!_editor.hasOpenText) {
      return 'none';
    }
    final text = _editor.text;
    switch (step) {
      case ['dispose']:
        for (final editor in _run._editors) {
          editor._loseFocus(text);
        }
        text.dispose();
      case ['type', final String typed]:
        _editor.type(typed);
      case ['paste', final String pasted, final bool pasteOnNewLine]:
        _editor.paste(pasted, pasteOnNewLine: pasteOnNewLine);
      case ['cut']:
        _editor.cut();
      case ['compose', final String composed, final int replaced]:
        _editor
          ..startComposition()
          ..compositionType(
            composed,
            replacePrevCharCount: replaced,
            replaceNextCharCount: 0,
            positionDelta: 0,
          )
          ..endComposition();
      case ['select', final List<Object?> selections]:
        _editor.setSelections(
          selections.map(_selection).toList(),
          source: 'test',
        );
      case ['edit', final range, final String inserted, final selection]:
        return _editor.edit(
          [SingleEditOperation(range: _range(range), text: inserted)],
          source: 'test',
          selections: selection == null ? null : (_) => [_selection(selection)],
        );
      case ['stop']:
        _editor.pushUndoStop();
      case ['unstop']:
        _editor.popUndoStop();
      case ['undo']:
        text.undo();
      case ['redo']:
        text.redo();
      case ['language', final String id]:
        text.setLanguage(id);
      case ['tabSize', final int size]:
        text.updateOptions(tabSize: size);
      case ['scroll', final int top, final int left]:
        _editor.scrollTo(top: top.toDouble(), left: left.toDouble());
      case ['reveal', final range]:
        _editor.reveal(_range(range), scrollType: .immediate);
      case ['focus', final bool hasFocus]:
        _editor.viewModel.hasFocus = hasFocus;
      case ['fold', final int from, final int to]:
        _editor.viewModel.setHiddenAreas([if (from > 0) Range(from, 1, to, 1)]);
      case ['decorate', final range]:
        _editor.changeDecorations(
          (accessor) => _decorations = accessor.deltaDecorations(_decorations, [
            if (range != null)
              ModelDeltaDecoration(
                range: _range(range),
                options: ModelDecorationOptions(description: 'test'),
              ),
          ]),
        );
      case ['save']:
        _states[text] = _editor.saveViewState();
      case ['restore']:
        if (_states[text] case final state?) {
          _editor.restoreViewState(state);
        }
      case ['top', final int line, final int column]:
        return [
          _editor.getTopForPosition(Position(line, column)),
          _editor.getBottomForLineNumber(line),
        ];
      case ['move', final Map<String, Object?> arguments]:
        CoreNavigationCommands.cursorDown.executeJson(
          _editor,
          arguments,
          'keyboard',
        );
      case _:
        throw ArgumentError.value(step, 'step');
    }
    return null;
  }

  void _listen(int listener) {
    void on<T>(String name, Event<T> event, [Object? Function(T)? describe]) =>
        event.listen((value) {
          _run._log.add([
            listener,
            name,
            describe?.call(value),
            _index,
            _editor.hasOpenText ? describeSelection(_editor.selection) : null,
          ]);
          if (listener == 0) {
            _run._react(name, this);
          }
        });

    List<Object?> describeTexts(EditorTextChangedEvent event) => [
      _run._indexOf(event.oldText),
      _run._indexOf(event.newText),
    ];
    on('willText', _editor.onWillChangeText, describeTexts);
    on('text', _editor.onDidChangeText, describeTexts);
    on(
      'content',
      _editor.onDidChangeContent,
      (event) => [
        event.versionId,
        event.isUndoing,
        event.isRedoing,
        event.isFlush,
        [
          for (final change in event.changes)
            [
              '${change.range}',
              change.rangeOffset,
              change.rangeLength,
              change.text,
            ],
        ],
      ],
    );
    on(
      'language',
      _editor.onDidChangeLanguage,
      (event) => [event.oldLanguage, event.newLanguage, event.source],
    );
    on(
      'textOptions',
      _editor.onDidChangeTextOptions,
      (event) => [
        event.tabSize,
        event.indentSize,
        event.insertSpaces,
        event.trimAutoWhitespace,
      ],
    );
    on('decorations', _editor.onDidChangeDecorations);
    on(
      'options',
      _editor.onDidChangeOptions,
      (event) => [
        event.hasChanged(.readOnly),
        event.hasChanged(.layoutInfo),
        event.hasChanged(.wordWrap),
        event.hasChanged(.fontInfo),
        event.hasChanged(.multiCursorLimit),
        event.hasChanged(.scrollBeyondLastLine),
      ],
    );
    on(
      'cursor',
      _editor.onDidChangeCursor,
      (event) => [
        event.selections.map(describeSelection).toList(),
        event.oldSelections?.map(describeSelection).toList(),
        event.modelVersionId,
        event.oldModelVersionId,
        event.source,
        event.reason.index,
      ],
    );
    on(
      'scroll',
      _editor.onDidScroll,
      (event) => [
        event.state.scrollTop,
        event.state.scrollLeft,
        event.state.scrollWidth,
        event.state.scrollHeight,
        event.scrollTopChanged,
        event.scrollLeftChanged,
        event.scrollWidthChanged,
        event.scrollHeightChanged,
      ],
    );
    on(
      'contentSize',
      _editor.onDidChangeContentSize,
      (event) => [
        event.contentWidth,
        event.contentHeight,
        event.contentWidthChanged,
        event.contentHeightChanged,
      ],
    );
    on('hidden', _editor.onDidChangeHiddenAreas);
    on('readOnly', _editor.onDidAttemptReadOnlyEdit);
    on('focus', _editor.onDidChangeTextFocus, (hasFocus) => hasFocus);
    on('willType', _editor.onWillType, (text) => text);
    on('didType', _editor.onDidType, (text) => text);
    on('paste', _editor.onDidPaste, (event) => '${event.range}');
    on('composition', _editor.onDidChangeComposition, (isOn) => isOn);
  }
}
