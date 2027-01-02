import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/browser/stable_editor_scroll.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart' show createFontInfo;
import '../scenario.dart';
import 'cursors.dart' show describeSelection;

/// Covers `codeEditorWidget.ts` without its view: two editors, which can show the
/// same text, get other texts, options, selections, edits and what a user types,
/// and come to their end. `cursorUndo.ts` and `anchorSelect.ts` keep something for each
/// of them. Two listeners each hear all of their events, others
/// hear the texts, and one of them does something itself.
class CodeEditorScenario extends Scenario {
  const CodeEditorScenario();

  @override
  String get name => 'codeEditor';

  @override
  Object? generate(Rng rng) {
    if (rng.below(6) == 0) return _generatePlaces(rng);
    // Both editors show a long text, of which the view of the second one was drawn.
    final isDrawn = rng.below(6) == 0;
    // The place of a long text is kept, in the middle of which the cursor is.
    final isKept = !isDrawn && rng.below(8) == 0;
    return {
      'texts': [
        for (var i = 0; i < 3; i++)
          [
            for (
              // With more than 99 the numbers of the lines get wider.
              var lines = switch (rng.below(12)) {
                _ when isDrawn || isKept => 60 + rng.below(40),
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
        if (isDrawn) ...[
          ['text', 0],
          ['other', 'text', 0],
          ['other', 'scroll', 100 + rng.below(700), 0],
          ['other', 'draw'],
          if (rng.below(2) == 0) ['draw'],
          [
            'react',
            const ['contentSize', 'scroll', 'options'][rng.below(3)],
            _maybeOther(
              rng,
              rng.below(3) == 0
                  ? ['options', _settings(rng)]
                  : ['scroll', 100 + rng.below(900), 0],
            ),
          ],
          rng.below(2) == 0
              ? ['type', '\n']
              : [
                  'edit',
                  [1, 1, 1 + rng.below(9), 1],
                  const ['', 'e\nf\n'][rng.below(2)],
                  null,
                ],
        ] else if (isKept) ...[
          ['text', 0],
          if (rng.below(2) == 0) ['space', _spaces(rng, 60)],
          [
            'select',
            [
              [
                for (var i = 0, n = 1 + rng.below(50); i < 2; i++) ...[n, 1],
              ],
            ],
          ],
          ['scroll', 100 + rng.below(700), 0],
          _keep(rng, [
            for (var i = 1 + rng.below(2); i > 0; i--)
              switch (rng.below(6)) {
                0 => ['scroll', 100 + rng.below(700), 0],
                1 => ['fold', 2, 2 + rng.below(30)],
                2 || 3 => ['space', _spaces(rng, 60)],
                _ => [
                  'edit',
                  [
                    for (var i = 0, n = 1 + rng.below(50); i < 2; i++) ...[
                      n + i * rng.below(3),
                      1,
                    ],
                  ],
                  const ['', 'e\n', 'e\nf\n'][rng.below(3)],
                  null,
                ],
              },
          ]),
        ] else if (rng.below(8) != 0)
          ['text', 0],
        if (rng.below(3) == 0) ['other', 'text', rng.below(2)],
        for (var i = 2 + rng.below(12); i > 0; i--) _step(rng),
      ],
    };
  }

  /// One editor whose cursors move and go back a lot, with few other changes.
  static Object? _generatePlaces(Rng rng) => {
    'texts': [
      for (var i = 0; i < 3; i++)
        [
          for (var lines = 1 + rng.below(9); lines > 0; lines--)
            const ['', 'ab', 'ab cd ef gh'][rng.below(3)],
        ].join('\n'),
    ],
    'settings': const {'selectionHighlight': false},
    'reactions': const <String, Object?>{},
    'steps': [
      ['text', 0],
      ['width', 700],
      for (var i = 15 + rng.below(40); i > 0; i--)
        switch (rng.below(24)) {
          < 8 => [
            'select',
            [for (var i = 1 + rng.below(3); i > 0; i--) _selection(rng)],
          ],
          < 18 => _place(rng),
          18 => ['scroll', rng.below(100), rng.below(600)],
          19 => [
            'edit',
            _range(rng),
            const ['', 'e', 'e\nf'][rng.below(3)],
            null,
          ],
          20 => ['type', 'a'],
          21 => ['undo'],
          22 => ['text', rng.below(2)],
          _ => [
            'move',
            const {'select': true},
          ],
        },
    ],
  };

  static List<Object?> _place(Rng rng) => [
    'place',
    [
      ...CursorUndoCommands.all,
      CursorUndoCommands.cursorUndo,
      ...SelectionAnchorCommands.all,
    ][rng.below(7)].id,
  ];

  static const _events = [
    ...['willText', 'text', 'content', 'content', 'language', 'textOptions'],
    ...['decorations', 'options', 'cursor', 'cursor', 'scroll', 'contentSize'],
    ...['hidden', 'readOnly', 'focus', 'willType', 'didType', 'paste'],
    'composition',
  ];

  static Map<String, Object?> _settings(Rng rng) => {
    // Upstream has no contributions here. The scenario `multicursor` has these marks.
    'selectionHighlight': false,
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

  /// The lines after which there is space, and its height.
  static List<List<int>> _spaces(Rng rng, [int lines = 12]) => [
    for (var i = rng.below(3); i > 0; i--)
      [rng.below(lines), 10 * (1 + rng.below(3))],
  ];

  static List<Object?> _keep(Rng rng, List<Object?> steps) => [
    'keep',
    const ['place', 'cursor'][rng.below(2)],
    ...steps,
  ];

  static List<Object?> _maybeOther(Rng rng, List<Object?> step) => [
    if (rng.below(4) == 0) 'other',
    ...step,
  ];

  static List<Object?> _step(Rng rng) => _maybeOther(rng, _stepOfOne(rng));

  static List<Object?> _stepOfOne(Rng rng) => switch (rng.below(41)) {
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
    // The view stays where it is when another editor edits only after that.
    30 || 31 || 32 || 33 => ['draw'],
    34 => ['space', _spaces(rng)],
    35 || 36 || 37 => _keep(rng, [
      switch (rng.below(4)) {
        0 => ['space', _spaces(rng)],
        1 => ['fold', 2, 2 + rng.below(3)],
        _ => _stepOfOne(rng),
      },
    ]),
    >= 39 => _place(rng),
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

/// The options of the texts of a [CodeEditor] that has [createEditorServices].
const editorTextOptions = TextModelCreationOptions(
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

/// Settings that are the same for all texts.
class const FixedConfiguration([final Map<String, Object?> _values = const {}])
    implements IConfigurationService {
  @override
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration => .none;

  @override
  Object? getValue(String section, [ConfigurationOverrides? overrides]) =>
      _values[section];
}

/// The services of an editor without a view, which writes its messages into [log]. What
/// they need goes with [store].
EditorServices createEditorServices(
  DisposableStore store,
  List<Object?> log, {
  IFindClipboard? findClipboard,
  IFindMemory? findMemory,
  List<EditorContribution<IDisposable>> contributions =
      EditorServices.defaultContributions,
  IConfigurationService configuration = const FixedConfiguration(),
}) => EditorServices(
  fontMeasurements: store.add(_Font()),
  themes: const _Theme(),
  scheduleAtNextAnimationFrame: (_) => Disposable.none,
  clipboard: PlainTextClipboard(
    read: () => throw UnimplementedError(),
    write: (_) => throw UnimplementedError(),
  ),
  notifications: _Notifications(log),
  findClipboard: findClipboard,
  findMemory: findMemory,
  contributions: contributions,
  configuration: configuration,
);

class _Run(final Map<String, Object?> input) {
  final _store = DisposableStore();
  final List<Object?> _log = [];
  late final _services = _store.add(createEditorServices(_store, _log));
  late final _texts = [
    for (final text in input['texts']! as List<Object?>)
      _services.createText(
        text! as String,
        // Otherwise the brackets are looked for when `run` asks for the
        // decorations.
        options: editorTextOptions,
      ),
  ];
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
      return [
        for (final step in input['steps']! as List<Object?>) _describe(step),
      ];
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
                      if (const [
                        'test',
                        'selection-anchor',
                      ].contains(decoration.options.description))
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
  ({ViewModel owner, List<WhitespaceId> ids})? _spaces;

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

  bool get _hidesLines =>
      !_editor.isDisposed && _editor.viewModel.hiddenAreas.isNotEmpty;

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
    if (step.first case final name && ('options' || 'tabSize')) {
      // Another editor can show the same text.
      final editors = name == 'tabSize' ? _run._editors : [this];
      // Who hears that all lines are shown can hide some again.
      do {
        for (final editor in editors) {
          editor._showAllLines();
        }
      } while (editors.any((editor) => editor._hidesLines));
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
      case ['width', final int width]:
        _editor.viewModel.viewLayout.maxLineWidth = width.toDouble();
      case ['scroll', final int top, final int left]:
        _editor.scrollTo(top: top.toDouble(), left: left.toDouble());
      case ['place', final String id]:
        final command = _run._services.commands[id]!;
        return [
          command.executeJson(_editor).status == CommandStatus.ran,
          switch (_editor
              .getContribution(SelectionAnchor.contribution)
              ?.position) {
            final position? => '$position',
            null => null,
          },
        ];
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
      case ['react', final String name, final List<Object?> step]:
        // From now on: the events of the start have gone by.
        _run._reactions[name] = step;
      case ['draw']:
        final CodeEditor(:viewModel) = _editor;
        viewModel.setViewport(
          viewModel.viewLayout.getLinesViewportData().startLineNumber,
        );
      case ['top', final int line, final int column]:
        return [
          _editor.getTopForPosition(Position(line, column)),
          _editor.getBottomForLineNumber(line),
        ];
      case ['space', final List<Object?> spaces]:
        final viewModel = _editor.viewModel;
        final before = identical(_spaces?.owner, viewModel)
            ? _spaces!.ids
            : const <WhitespaceId>[];
        viewModel.viewLayout.changeWhitespace((accessor) {
          before.forEach(accessor.removeWhitespace);
          _spaces = (
            owner: viewModel,
            ids: [
              for (final space in spaces)
                if (space! as List<Object?> case [
                  final int line,
                  final int height,
                ])
                  accessor.insertWhitespace(
                    line < viewModel.lineCount ? line : viewModel.lineCount,
                    ordinal: 0,
                    height: height,
                    minWidth: 0,
                  ),
            ],
          );
        });
      case ['keep', final String what, ...final steps]:
        final scroll = StableEditorScroll(_editor);
        final results = [for (final step in steps) run(step! as List<Object?>)];
        if (what == 'place') {
          scroll.restore();
        } else {
          scroll.restoreCursor();
        }
        return results;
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
