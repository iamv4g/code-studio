import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart';
import 'line_projection.dart';
import 'view_decorations.dart';

const _languageConfiguration = LanguageConfiguration(
  brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
);

/// Covers `viewModelImpl.ts`: what the view and others are told, and what the
/// view shows, while a user types, folds, scrolls and changes the settings.
///
/// The settings that upstream reads only once are the same in all of an input;
/// port/notes/view_model.md names them.
class ViewModelScenario extends Scenario {
  const ViewModelScenario();

  static const _texts = [
    ...['a', 'bc ', 'def', ' ', '\t', 'ế', '😀', '漢', 'ש', '#', '"'],
    ...['{', '}', '(', ')', '\n', '\n', '\n', '\n\t', '\n  ', '\n\n'],
  ];

  /// Those that only tell something are rare.
  static const _kinds = [
    ...['edit', 'edit', 'edit', 'undo', 'type', 'type', 'paste', 'cut'],
    ...['hide', 'hide', 'hide', 'decorate', 'decorate', 'decorate'],
    ...['configure', 'configure', 'scroll', 'scroll', 'scroll', 'viewport'],
    ...['tabSize', 'select', 'select', 'focus', 'zones', 'zones', 'value'],
    ...['eol', 'theme', 'composition', 'stabilized', 'reveal', 'batch'],
  ];

  @override
  String get name => 'viewModel';

  static String _text(Rng rng, int length) => [
    for (var i = rng.below(length); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static List<int> _numbers(Rng rng, int count) => [
    for (var i = 0; i < count; i++) rng.below(1000000),
  ];

  static Map<String, Object?> _settings(Rng rng, int from) => {
    for (final MapEntry(:key, value: values) in const <String, List<Object>>{
      'wordWrap': ['off', 'on', 'wordWrapColumn', 'wordWrapColumn', 'bounded'],
      'wordWrapColumn': [3, 5, 8, 13],
      'wrappingIndent': ['none', 'same', 'indent', 'deepIndent'],
      'wrappingStrategy': ['simple', 'advanced'],
      'wordBreak': ['normal', 'keepAll'],
      'readOnly': [true, false, false],
      'renderValidationDecorations': ['editable', 'on', 'off'],
      'cursorSurroundingLines': [0, 1, 2, 7],
      'stickyScroll': [
        {'enabled': false},
        {'maxLineCount': 2},
        {'maxLineCount': 7},
      ],
      'scrollBeyondLastLine': [true, false],
      'padding': [
        {'top': 7, 'bottom': 3},
        {'top': 0},
      ],
      'multiCursorMergeOverlapping': [true],
      'emptySelectionClipboard': [true, false],
    }.entries)
      if (rng.below(from) == 0) key: values[rng.below(values.length)],
  };

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(4) == 0 ? 150 : 50),
    'tabSize': 1 + rng.below(4),
    'editors': 1 + rng.below(2),
    'settings': {
      ..._settings(rng, 2),
      if (rng.below(4) == 0) 'allowVariableLineHeights': false,
      if (rng.below(4) == 0) 'allowVariableFonts': false,
    },
    'steps': [
      for (var i = 1 + rng.below(7); i > 0; i--)
        {
          'kind': _kinds[rng.below(_kinds.length)],
          'numbers': _numbers(rng, 3 + 2 * rng.below(3)),
          'text': _text(rng, 8),
          'settings': _settings(rng, 5),
          'probes': _numbers(rng, 6),
        },
      if (rng.below(8) == 0) ..._splitLineEndings(rng),
    ],
  };

  /// An edit that can leave the end of a decoration with injected text between
  /// `\r` and `\n`, which the other steps nearly never do.
  static List<Object?> _splitLineEndings(Rng rng) => [
    for (final (kind, numbers, text) in [
      ('eol', [0, 0, 0], ''),
      (
        'decorate',
        [
          // The flags of an injected text, see _createOptions
          for (var i = 0; i < 2; i++) ...[
            24 + 96 * rng.below(10000),
            4 * rng.below(100000),
          ],
        ],
        '',
      ),
      (
        'edit',
        [3 * rng.below(100000), ..._numbers(rng, 2)],
        '${_text(rng, 3)}\n\n',
      ),
    ])
      {
        'kind': kind,
        'numbers': numbers,
        'text': text,
        'settings': const <String, Object?>{},
        'probes': _numbers(rng, 6),
      },
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registration = tokenizationRegistry.register(
      'plaintext',
      const CommentTokenizer(),
    );
    final model = createModel(
      input['text']! as String,
      Configurations(_languageConfiguration),
      tabSize: input['tabSize']! as int,
    );
    final editor = _Editor(model, input);
    // An undo can fail next to half of a surrogate pair, see
    // port/notes/model.md.
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) =>
        editor._log.add(['unexpected']);
    try {
      return [
        editor.describe(const [0, 1, 2, 3, 4, 5]),
        for (final step
            in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
          editor.perform(step),
      ];
    } finally {
      editor.dispose();
      model.dispose();
      registration.dispose();
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

/// Options that change in the middle of a scenario.
class ChangingConfiguration(
  Map<String, Object?> settings,
  final void Function(Object? entry) _log,
) implements IEditorConfiguration {
  final _onDidChange = Emitter<ConfigurationChangedEvent>();
  Map<String, Object?> _settings = settings;

  @override
  ComputedEditorOptions options = computeOptions(settings);

  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast => _onDidChange.event;
  @override
  Event<ConfigurationChangedEvent> get onDidChange => _onDidChange.event;

  void update(Map<String, Object?> settings, int height, int lineHeight) {
    final before = options;
    _settings = {..._settings, ...settings};
    options = computeOptions(
      _settings,
      height: height.toDouble(),
      lineHeight: lineHeight,
    );
    if (options.changesFrom(before) case final event?) {
      _onDidChange.fire(event);
    }
  }

  @override
  set modelLineCount(int value) => _log(['lines', value]);

  @override
  set viewLineCount(int value) => _log(['viewLines', value]);

  @override
  void dispose() => _onDidChange.dispose();
}

class const _Theme() implements IColorTheme, IThemeService {
  @override
  EditorColorScheme get type => .dark;

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) => null;

  @override
  bool defines(ThemeColor color) => false;

  @override
  IColorTheme get colorTheme => this;

  @override
  Event<IColorTheme> get onDidColorThemeChange => _changed.event;
  static final _changed = Emitter<IColorTheme>();

  void change() => _changed.fire(this);
}

class _Editor(final TextModel _model, final Map<String, Object?> _input)
    extends ViewEventHandler
    implements IAttachedView {
  static final _factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );
  static const _theme = _Theme();
  static const _sources = [null, 'a', 'b'];

  List<Object?> _log = [];
  List<String> _decorationIds = [];
  final List<WhitespaceId> _zones = [];

  late final _configuration = ChangingConfiguration(
    _input['settings']! as Map<String, Object?>,
    (entry) => _log.add(entry),
  );
  late final _attached = [
    for (var i = _input['editors']! as int; i > 0; i--)
      _model.onBeforeAttached(),
  ];
  late final _viewModel = ViewModel(
    editorId: 1,
    configuration: _configuration,
    model: _model,
    advancedLineBreaksComputerFactory: _factory,
    simpleLineBreaksComputerFactory: _factory,
    scheduleAtNextAnimationFrame: (_) => throw StateError('No animation'),
    languageConfigurationService: Configurations(_languageConfiguration),
    themeService: _theme,
    attachedView: this,
  );

  this {
    _attached;
    _viewModel.addViewEventHandler(this);
    registerDisposable(
      _viewModel.onEvent.listen((event) => _log.add(_describeOutgoing(event))),
    );
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _attached.forEach(_model.onBeforeDetached);
    _configuration.dispose();
    super.dispose();
  }

  @override
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  }) => _log.add([
    'visible',
    [
      for (final (:startLineNumber, :endLineNumber) in visibleLines)
        [startLineNumber, endLineNumber],
    ],
    stabilized,
  ]);

  @override
  void handleEvents(List<ViewEvent> events) {
    ViewEvent? previous;
    for (final event in events) {
      // A change of the options can say more than once that all decorations
      // have changed.
      if (!_changesAllDecorations(event) || !_changesAllDecorations(previous)) {
        _log.add(_describeViewEvent(event));
      }
      previous = event;
    }
  }

  static bool _changesAllDecorations(ViewEvent? event) =>
      event is ViewDecorationsChangedEvent &&
      event.affectsMinimap &&
      event.affectsOverviewRuler &&
      event.affectsGlyphMargin &&
      event.affectsLineNumber;

  Object? perform(Map<String, Object?> step) {
    _log = [];
    _run(
      step['kind']! as String,
      (step['numbers']! as List<Object?>).cast(),
      step['text']! as String,
      step['settings']! as Map<String, Object?>,
    );
    return [
      // They decide about the order of decorations with the same range when
      // lines are hidden.
      [for (final id in _decorationIds) id.split(';')[1]],
      _log, describe((step['probes']! as List<Object?>).cast()),
    ];
  }

  Position _positionAt(int number) =>
      _model.getPositionAt(number % (_model.getValueLength() + 1));

  int _viewLineAt(int number) => 1 + number % _viewModel.lineCount;

  /// The ranges between two of the [numbers] each.
  List<Range> _ranges(List<int> numbers) => [
    for (var i = 0; i + 1 < numbers.length; i += 2)
      .fromPositions(_positionAt(numbers[i]), _positionAt(numbers[i + 1])),
  ];

  static Selection _toSelection(Range range, {bool isBackwards = false}) =>
      isBackwards
      ? .fromPositions(range.endPosition, range.startPosition)
      : .fromPositions(range.startPosition, range.endPosition);

  void _run(
    String kind,
    List<int> numbers,
    String text,
    Map<String, Object?> settings,
  ) {
    final [first, second, third, ...] = numbers;
    switch (kind) {
      case 'edit':
        final offsets = [
          for (final number in numbers) number % (_model.getValueLength() + 1),
        ]..sort();
        final edits = [
          for (var i = 0; i + 1 < offsets.length; i += 2)
            // Two that touch can count as one over the other.
            if (i == 0 || offsets[i] > offsets[i - 1])
              SingleEditOperation(
                range: .fromPositions(
                  _model.getPositionAt(offsets[i]),
                  _model.getPositionAt(offsets[first % 3 == 0 ? i + 1 : i]),
                ),
                text: i % 4 == 0 ? text : 'x',
              ),
        ];
        if (second.isEven) {
          _viewModel.executeEdits(
            'test',
            edits,
            (_) => null,
            .unknown(name: 'test'),
          );
        } else {
          _model.pushEditOperations(null, edits, (_) => null);
        }
      case 'undo':
        _model.undo();
      case 'type':
        _viewModel.type(text, kKeyboardSource);
      case 'paste':
        _viewModel.paste(
          text,
          pasteOnNewLine: first.isEven,
          source: kKeyboardSource,
        );
      case 'cut':
        _viewModel.cut(kKeyboardSource);
      case 'hide':
        _viewModel.setHiddenAreas(
          [
            for (var i = 1; i + 1 < numbers.length; i += 2)
              if (1 + numbers[i] % _model.lineCount case final from)
                Range(from, 1, from + numbers[i + 1] % 4, 1),
          ]..sort(Range.compareRangesUsingStarts),
          source: _sources[first % 3],
        );
      case 'decorate':
        _decorationIds = _model.deltaDecorations(_decorationIds, [
          for (final (i, range) in _ranges(numbers).indexed)
            ModelDeltaDecoration(
              range: range,
              options: _createOptions(
                numbers[2 * i] ^ (numbers[2 * i + 1] << 3),
              ),
            ),
        ], ownerId: first % 3);
      case 'configure':
        _showOneSource();
        _configuration.update(
          settings,
          40 + first % 200,
          second % 4 == 0 ? 10 + third % 20 : 19,
        );
      case 'tabSize':
        _showOneSource();
        _model.updateOptions(tabSize: 1 + first % 4);
      case 'scroll':
        final layout = _viewModel.viewLayout;
        layout.setScrollPosition(
          .immediate,
          scrollTop: (first % (layout.scrollHeight + 1)).toDouble(),
          scrollLeft: (second % 50).toDouble(),
        );
        if (third % 3 > 0) {
          _setViewport();
        }
      case 'viewport':
        _setViewport();
      case 'select':
        _viewModel.setSelections('test', [
          for (final range in _ranges(numbers))
            _toSelection(range, isBackwards: first.isOdd),
        ]);
      case 'focus':
        _viewModel
          ..hasFocus = first.isEven
          ..hasWidgetFocus = second.isEven;
      case 'zones':
        _viewModel.changeWhitespace((accessor) {
          final index = second % (_zones.length + 1);
          final afterLineNumber = first % (_viewModel.lineCount + 1);
          if (index == _zones.length) {
            _zones.add(
              accessor.insertWhitespace(
                afterLineNumber,
                ordinal: second % 5,
                height: third % 60,
                minWidth: first % 40,
              ),
            );
          } else if (third.isEven) {
            accessor.changeOneWhitespace(
              _zones[index],
              afterLineNumber: afterLineNumber,
              height: third % 60,
            );
          } else {
            accessor.removeWhitespace(_zones.removeAt(index));
          }
        });
      case 'value':
        _model.setValue(text);
      case 'eol':
        _model.pushEol(first.isEven ? .crlf : .lf);
      case 'theme':
        _theme.change();
      case 'composition':
        first.isEven
            ? _viewModel.onCompositionStart()
            : _viewModel.onCompositionEnd();
      case 'stabilized':
        _viewModel.visibleLinesStabilized();
      case 'reveal':
        _reveal(first, second, third);
      case 'batch':
        _viewModel.batchEvents(
          () => _viewModel
            ..setSelections('test', [
              for (final range in _ranges([first, second])) _toSelection(range),
            ])
            ..hasFocus = third.isEven
            ..type(text, kKeyboardSource),
        );
      default:
        throw UnimplementedError(kind);
    }
  }

  void _reveal(int first, int second, int third) {
    switch (first % 6) {
      case 0:
        _viewModel.revealAllCursors(
          'test',
          horizontally: second.isEven,
          minimally: third.isEven,
        );
      case 1:
        _viewModel.revealPrimaryCursor(
          'test',
          horizontally: second.isEven,
          minimally: third.isEven,
        );
      case 2:
        _viewModel.revealTopMostCursor('test');
      case 3:
        _viewModel.revealBottomMostCursor('test');
      case 4:
        _viewModel.restoreSelections([
          for (final range in _ranges([second, third])) _toSelection(range),
        ]);
      case _:
        _viewModel.revealRange(
          'test',
          Range(1, 1, _viewLineAt(third), 1),
          verticalType: VerticalRevealType.values[second % 5],
          horizontally: second.isEven,
          scrollType: .values[third % 2],
        );
    }
  }

  void _setViewport() => _viewModel.setViewport(
    _viewModel.viewLayout.getLinesViewportData().startLineNumber,
  );

  /// The scenario of the lines says why both have to hide the same lines before
  /// all lines are made anew.
  void _showOneSource() {
    final areas = _viewModel.hiddenAreas;
    _viewModel
      ..setHiddenAreas(const [], source: _sources[1])
      ..setHiddenAreas(const [], source: _sources[2])
      ..setHiddenAreas(areas, source: _sources[0]);
  }

  Object? describe(List<int> probes) {
    final layout = _viewModel.viewLayout;
    final [from, to] = [_viewLineAt(probes[0]), _viewLineAt(probes[1])]..sort();
    final range = Range(
      from,
      _viewModel.getLineMinColumn(from),
      to,
      _viewModel.getLineMaxColumn(to),
    );
    final active = _viewLineAt(probes[2]);
    final position = Position(
      active,
      1 + probes[3] % _viewModel.getLineMaxColumn(active),
    );
    final data = layout.getLinesViewportData();
    final state = _viewModel.saveState();
    final restored = _viewModel.reduceRestoreState((
      scrollLeft: 3,
      firstPosition: _positionAt(probes[4]),
      firstPositionDeltaTop: probes[5] % 9,
    ));
    final textRanges = _ranges(probes);
    final offset = _model.getOffsetAt(
      _viewModel.coordinatesConverter.convertViewPositionToModelPosition(
        position,
      ),
    );
    List<Object?> copied({
      required bool emptySelectionClipboard,
      required bool forceCrlf,
    }) => [
      for (final (:range, :text) in _viewModel.getPlainTextToCopy(
        [...textRanges, .fromPositions(textRanges.first.startPosition)],
        emptySelectionClipboard: emptySelectionClipboard,
        forceCrlf: forceCrlf,
      ))
        ['$range', text],
    ];
    return [
      [
        for (var line = 1; line <= _viewModel.lineCount; line++)
          [
            _viewModel.getLineContent(line),
            _viewModel.getLineLength(line),
            _viewModel.getLineMinColumn(line),
            _viewModel.getLineMaxColumn(line),
            _viewModel.getLineFirstNonWhitespaceColumn(line),
            _viewModel.getLineLastNonWhitespaceColumn(line),
            _viewModel.getViewLineContinuesWithWrappedLine(line),
            _viewModel.getLineIndentColumn(line),
            _viewModel.getTextDirection(line).index,
            layout.getVerticalOffsetForLineNumber(line),
            layout.getLineHeightForLineNumber(line),
          ],
      ],
      [
        layout.scrollHeight,
        layout.scrollWidth,
        layout.currentScrollTop,
        layout.currentScrollLeft,
      ],
      [
        data.startLineNumber,
        data.endLineNumber,
        data.completelyVisibleStartLineNumber,
        data.completelyVisibleEndLineNumber,
      ],
      _toTexts(_viewModel.hiddenAreas),
      _viewModel.selections.map(describeSelection).toList(),
      [
        for (final CursorState(:viewState) in _viewModel.cursorStates)
          describeSelection(viewState.selection),
      ],
      '${_viewModel.completelyVisibleViewRange}',
      '${_viewModel.getCompletelyVisibleViewRangeAtScrollTop(probes[0] % 300)}',
      _toTexts(_viewModel.visibleRanges),
      _toTexts(_viewModel.visibleRangesPlusViewportAboveBelow),
      '${_viewModel.getViewRangeWithCursorPadding(range)}',
      [state.scrollLeft, '${state.firstPosition}', state.firstPositionDeltaTop],
      [
        ['scrollLeft', restored.scrollLeft],
        ['scrollTop', restored.scrollTop],
      ],
      [
        for (final line in [from, from + 1, to])
          if (line <= to)
            _describeRenderingData(
              _viewModel.getViewportViewLineRenderingData(range, line),
            ),
      ],
      _describeRenderingData(_viewModel.getViewLineRenderingData(active)),
      [
        for (final decoration in _withoutTracked(
          _viewModel.getDecorationsInViewport(range),
        ))
          ['${decoration.range}', decoration.options.description],
      ],
      [
        for (final decoration in _withoutTracked(
          _viewModel.getMinimapDecorationsInRange(range),
        ))
          ['${decoration.range}', decoration.options.description],
      ],
      [
        for (final group in _viewModel.getAllOverviewRulerDecorations(_theme))
          [
            '${group.color}',
            group.zIndex,
            [
              for (final (:lane, :from, :to) in group.lines) ...[
                lane.value,
                from,
                to,
              ],
            ],
          ],
      ],
      _viewModel.getFontSizeAtPosition(_positionAt(probes[0])),
      [
        for (final eol in EndOfLinePreference.values)
          [
            _viewModel.getValueInRange(range, eol),
            _viewModel.getValueLengthInRange(range, eol),
          ],
      ],
      offset + 1 > _model.getValueLength()
          ? null
          : '${_viewModel.modifyPosition(position, 1)}',
      [
        for (final sign in [-1, 1])
          '${_viewModel.deduceModelPositionRelativeToViewPosition(position, sign * (probes[4] % 7), probes[5] % 2)}',
      ],
      [
        copied(emptySelectionClipboard: true, forceCrlf: true),
        copied(emptySelectionClipboard: true, forceCrlf: false),
        copied(emptySelectionClipboard: false, forceCrlf: false),
      ],
      _viewModel.cursorConfig.tabSize,
      _viewModel.cursorConfig.readOnly,
    ];
  }

  /// Without the ranges that the model tracks for the cursors and the viewport.
  static Iterable<ViewModelDecoration> _withoutTracked(
    List<ViewModelDecoration> decorations,
  ) => decorations.where(
    (decoration) => !decoration.options.description.startsWith('tracked-range'),
  );

  static List<String> _toTexts(List<Range> ranges) => [
    for (final range in ranges) '$range',
  ];

  static ModelDecorationOptions _createOptions(int flags) {
    bool has(int bit) => flags & bit != 0;
    return ModelDecorationOptions(
      description: '$flags',
      isWholeLine: has(1),
      inlineClassName: has(2) ? 'inline' : null,
      className: has(4) ? 'squiggly-error' : null,
      after: has(8) && has(16)
          ? InjectedTextOptions(content: has(4096) ? 'after' : 'aftér')
          : null,
      lineHeight: has(16) && has(32) ? (has(64) ? 1.5 : 2) : null,
      textDirection: has(64) ? (has(128) ? .rtl : .ltr) : null,
      overviewRuler: has(128)
          ? ModelDecorationOverviewRulerOptions(
              color: FixedDecorationColor(
                .fromHex(has(256) ? '#ff0000' : '#00ff00'),
              ),
              position: has(512) ? .left : .right,
            )
          : null,
      zIndex: (flags >> 8) % 3,
      fontSize: has(512) && has(2) ? '20px' : null,
      fontWeight: has(512) && has(1024) ? 'bold' : null,
      showIfCollapsed: has(2048),
    );
  }

  static Object? _describeRenderingData(ViewLineRenderingData data) => [
    describeViewLine(
      ViewLineData(
        content: data.line.content,
        continuesWithWrappedLine: data.line.continuesWithWrappedLine,
        minColumn: data.line.minColumn,
        startVisibleColumn: data.line.startVisibleColumn,
        tokens: data.line.tokens,
        hasInjectedText: data.line.hasInjectedText,
        inlineDecorations: const [],
      ),
    ),
    data.isBasicAscii,
    data.containsRtl,
    data.tabSize,
    data.textDirection.index,
    data.hasVariableFonts,
    [
      for (final InlineDecoration(:range, :inlineClassName, :type)
          in data.inlineDecorations)
        ['$range', inlineClassName, type.index],
    ],
  ];

  static Object? _describeViewEvent(ViewEvent event) => switch (event) {
    ViewCompositionStartEvent() => ['compositionStart'],
    ViewCompositionEndEvent() => ['compositionEnd'],
    ViewConfigurationChangedEvent() => [
      'configuration',
      event.hasChanged(.layoutInfo),
      event.hasChanged(.readOnly),
    ],
    ViewCursorStateChangedEvent() => [
      'cursors',
      event.selections.map(describeSelection).toList(),
      event.modelSelections.map(describeSelection).toList(),
      event.reason.index,
    ],
    ViewDecorationsChangedEvent() => [
      'decorations',
      event.affectsMinimap,
      event.affectsOverviewRuler,
      event.affectsGlyphMargin,
      event.affectsLineNumber,
    ],
    ViewFlushedEvent() => ['flushed'],
    ViewFocusChangedEvent(:final isFocused) => ['focused', isFocused],
    ViewLanguageConfigurationEvent() => ['languageConfiguration'],
    ViewLineMappingChangedEvent() => ['mapping'],
    ViewLinesChangedEvent(:final fromLineNumber, :final count) => [
      'changed',
      fromLineNumber,
      count,
    ],
    ViewLinesDeletedEvent(:final fromLineNumber, :final toLineNumber) => [
      'deleted',
      fromLineNumber,
      toLineNumber,
    ],
    ViewLinesInsertedEvent(:final fromLineNumber, :final toLineNumber) => [
      'inserted',
      fromLineNumber,
      toLineNumber,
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
    ViewScrollChangedEvent(:final source) => [
      'scrolled',
      source.state.scrollWidth,
      source.state.scrollLeft,
      source.state.scrollHeight,
      source.state.scrollTop,
    ],
    ViewThemeChangedEvent() => ['theme'],
    ViewTokensChangedEvent(:final ranges) => ['tokens', _toLines(ranges)],
    ViewTokensColorsChangedEvent() => ['tokensColors'],
    ViewZonesChangedEvent() => ['zones'],
  };

  static List<Object?> _toLines(
    List<({int fromLineNumber, int toLineNumber})> ranges,
  ) => [
    for (final (:fromLineNumber, :toLineNumber) in ranges)
      [fromLineNumber, toLineNumber],
  ];

  static Object? _describeOutgoing(OutgoingViewModelEvent event) =>
      switch (event) {
        ContentSizeChangedEvent() => [
          'out size',
          event.contentWidth,
          event.contentHeight,
          event.contentWidthChanged,
          event.contentHeightChanged,
        ],
        FocusChangedEvent(:final oldHasFocus, :final hasFocus) => [
          'out focus',
          oldHasFocus,
          hasFocus,
        ],
        WidgetFocusChangedEvent(:final oldHasFocus, :final hasFocus) => [
          'out widgetFocus',
          oldHasFocus,
          hasFocus,
        ],
        ScrollChangedEvent(:final state, :final scrollTopChanged) => [
          'out scroll',
          state.scrollWidth,
          state.scrollLeft,
          state.scrollHeight,
          state.scrollTop,
          scrollTopChanged,
        ],
        OutgoingViewZonesChangedEvent() => ['out zones'],
        HiddenAreasChangedEvent() => ['out hidden'],
        ReadOnlyEditAttemptEvent() => ['out readOnly'],
        CursorStateChangedEvent() => [
          'out cursors',
          event.oldSelections?.map(describeSelection).toList(),
          event.selections.map(describeSelection).toList(),
          event.oldModelVersionId,
          event.modelVersionId,
          event.source,
          event.reason.index,
          event.reachedMaxCursorCount,
        ],
        OutgoingModelDecorationsChangedEvent() => ['out decorations'],
        OutgoingModelLanguageChangedEvent() => ['out language'],
        OutgoingModelLanguageConfigurationChangedEvent() => [
          'out languageConfiguration',
        ],
        OutgoingModelContentChangedEvent(:final event) => [
          'out content',
          event.versionId,
          event.changes.length,
        ],
        OutgoingModelOptionsChangedEvent(:final event) => [
          'out options',
          event.tabSize,
        ],
        OutgoingModelTokensChangedEvent(:final event) => [
          'out tokens',
          _toLines(event.ranges),
        ],
        OutgoingModelLineHeightChangedEvent(:final event) => [
          'out heights',
          [
            for (final ModelLineHeightChanged(
                  :ownerId,
                  :lineNumber,
                  :lineHeightMultiplier,
                )
                in event.changes)
              [ownerId, lineNumber, lineHeightMultiplier],
          ],
        ],
        OutgoingModelFontChangedEvent(:final event) => [
          'out fonts',
          [
            for (final ModelFontChanged(:ownerId, :lineNumber) in event.changes)
              [ownerId, lineNumber],
          ],
        ],
      };
}
