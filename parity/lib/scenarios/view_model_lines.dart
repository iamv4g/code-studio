import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_lines.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'line_projection.dart';
import 'view_decorations.dart';

/// Covers `viewModelLines.ts` and `viewModelDecorations.ts`: the lines of a view
/// while the text, the decorations, the folded lines and the settings change.
class ViewModelLinesScenario extends Scenario {
  const ViewModelLinesScenario();

  static const _texts = [
    ...['a', 'b', 'cd ', ' ', ' ', '\t', '\t', 'ế', '😀', '漢', '#', '"'],
    ...['{', '{', '}', '}', '(', ')', '\n', '\n', '\n', '\n\t', '\n  '],
    '\n\n',
  ];

  @override
  String get name => 'viewModelLines';

  static String _text(Rng rng, int length) => [
    for (var i = rng.below(length); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static List<int> _numbers(Rng rng, int count) => [
    for (var i = 0; i < count; i++) rng.below(1000000),
  ];

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(4) == 0 ? 120 : 40),
    'asIs': rng.below(12) == 0,
    'tabSize': 1 + rng.below(4),
    'column': rng.below(3) == 0 ? -1 : 2 + rng.below(12),
    'indent': rng.below(4),
    'options': {
      'readOnly': rng.below(2) == 0,
      'allowVariableFonts': rng.below(2) == 0,
      'renderValidationDecorations': const [
        ...['editable', 'on', 'off'],
      ][rng.below(3)],
    },
    'steps': [
      for (var i = 1 + rng.below(6); i > 0; i--)
        {
          'kind': rng.below(16),
          'numbers': _numbers(rng, 2 * rng.below(4)),
          'texts': [for (var i = 1 + rng.below(2); i > 0; i--) _text(rng, 8)],
          'flags': [for (var i = 0; i < 3; i++) rng.below(4096)],
          'probes': _numbers(rng, 8),
          'fold': rng.below(4) == 0 ? rng.below(1000000) : null,
        },
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registration = tokenizationRegistry.register(
      'plaintext',
      const CommentTokenizer(),
    );
    final model = createModel(
      input['text']! as String,
      Configurations(
        const LanguageConfiguration(
          brackets: [(open: '{', close: '}'), (open: '(', close: ')')],
        ),
      ),
      tabSize: input['tabSize']! as int,
    );
    final view = _View(model, input);
    try {
      return [
        view.describe(const [0, 1, 2, 3, 4, 5, 6, 7]),
        for (final step
            in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
          view.perform(step),
      ];
    } finally {
      view.dispose();
      model.dispose();
      registration.dispose();
    }
  }
}

/// Applies the changes of the text as `viewModelImpl.ts` does.
class _View(final TextModel _model, final Map<String, Object?> _input)
    implements IViewModel {
  static final _factory = MonospaceLineBreaksComputerFactory(
    breakBeforeCharacters:
        EditorOption.wordWrapBreakBeforeCharacters.defaultValue,
    breakAfterCharacters:
        EditorOption.wordWrapBreakAfterCharacters.defaultValue,
  );

  int _column = _input['column']! as int;
  int _indent = _input['indent']! as int;
  final List<Object?> _events = [];
  List<String> _decorationIds = [];
  List<String> _foldIds = [];

  late final IViewModelLines _lines = _input['asIs']! as bool
      ? ViewModelLinesFromModelAsIs(_model)
      : ViewModelLinesFromProjectedModel(
          editorId: 1,
          model: _model,
          advancedLineBreaksComputerFactory: _factory,
          simpleLineBreaksComputerFactory: _factory,
          tabSize: _model.options.tabSize,
          wrapping: _wrapping,
        );
  late final _converter = _lines.coordinatesConverter;
  late final _decorations = ViewModelDecorations(
    editorId: 1,
    model: _model,
    configuration: _Configuration(
      computeOptions(_input['options']! as Map<String, Object?>),
    ),
    lines: _lines,
    coordinatesConverter: _converter,
  );

  this {
    _lines;
    _model
      ..registerViewModel(this)
      ..onDidChangeDecorations.listen((_) => _decorations.reset());
  }

  WrappingSettings get _wrapping => WrappingSettings(
    fontInfo: computeOptions(const {}).get(.fontInfo),
    wrappingStrategy: _indent.isEven ? .simple : .advanced,
    wrappingColumn: _column,
    wrappingIndent: WrappingIndent.values[_indent],
    wordBreak: .normal,
    wrapOnEscapedLineFeeds: false,
    useTwoCellFullwidthCharacters: true,
  );

  void dispose() {
    _model.unregisterViewModel(this);
    _lines.dispose();
  }

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {}

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    final (changes, versionId) = switch (event) {
      InternalModelContentChangeEvent(:final rawContentChangedEvent) => (
        rawContentChangedEvent.changes,
        rawContentChangedEvent.versionId,
      ),
      ModelInjectedTextChangedEvent(:final changes) => (changes, null),
    };
    final computer = _lines.createLineBreaksComputer();
    for (final change in changes) {
      switch (change) {
        case ModelRawLinesInserted(:final fromLineNumberPostEdit, :final count):
          for (var i = 0; i < count; i++) {
            computer.addRequest(fromLineNumberPostEdit + i, null);
          }
        case ModelRawLineChanged(:final lineNumberPostEdit):
          computer.addRequest(lineNumberPostEdit, null);
        case _:
      }
    }
    final breaks = computer.finalize();
    var next = 0;
    for (final change in changes) {
      switch (change) {
        case ModelRawFlush():
          _lines.onModelFlushed();
          _decorations.reset();
          _events.add('flush');
        case ModelRawLinesDeleted(:final fromLineNumber, :final toLineNumber):
          _log(
            _lines.onModelLinesDeleted(versionId, fromLineNumber, toLineNumber),
          );
        case ModelRawLinesInserted(:final fromLineNumber, :final count):
          _log(
            _lines.onModelLinesInserted(
              versionId,
              fromLineNumber,
              fromLineNumber + count - 1,
              breaks.sublist(next, next += count),
            ),
          );
        case ModelRawLineChanged(:final lineNumber):
          final change = _lines.onModelLineChanged(
            versionId,
            lineNumber,
            breaks[next++],
          );
          _events.add(change.lineMappingChanged);
          _log(change.changed);
          _log(change.inserted);
          _log(change.deleted);
        case ModelRawEolChanged():
      }
    }
    if (versionId != null) {
      _lines.acceptVersionId(versionId);
    }
    _decorations.reset();
  }

  void _log(ViewEvent? event) => _events.add(switch (event) {
    ViewLinesChangedEvent(:final fromLineNumber, :final count) => [
      'changed',
      fromLineNumber,
      count,
    ],
    ViewLinesInsertedEvent(:final fromLineNumber, :final toLineNumber) => [
      'inserted',
      fromLineNumber,
      toLineNumber,
    ],
    ViewLinesDeletedEvent(:final fromLineNumber, :final toLineNumber) => [
      'deleted',
      fromLineNumber,
      toLineNumber,
    ],
    _ => null,
  });

  Object? perform(Map<String, Object?> step) {
    _events.clear();
    final numbers = (step['numbers']! as List<Object?>).cast<int>();
    final texts = (step['texts']! as List<Object?>).cast<String>();
    final flags = (step['flags']! as List<Object?>).cast<int>();
    Object? changed;
    switch (step['kind']! as int) {
      case < 5:
        final offsets = [
          for (final number in numbers) number % (_model.getValueLength() + 1),
        ]..sort();
        _model.pushEditOperations(null, [
          for (var i = 0; i + 1 < offsets.length; i += 2)
            // Two that touch can count as one over the other.
            if (i == 0 || offsets[i] > offsets[i - 1])
              SingleEditOperation(
                range: .fromPositions(
                  _model.getPositionAt(offsets[i]),
                  _model.getPositionAt(offsets[i + 1]),
                ),
                text: texts[i ~/ 2 % texts.length],
                // As when a text is formatted
                forceMoveMarkers: flags[i ~/ 2].isOdd,
              ),
        ], (_) => null);
      case 5:
        _model.undo();
      case 6 || 7 || 8 || 9:
        changed = _lines.setHiddenAreas([
          for (var i = 0; i + 1 < numbers.length; i += 2)
            if (1 + numbers[i] % _model.lineCount case final from)
              Range(from, 1, from + numbers[i + 1] % 4, 1),
        ]);
        _decorations.reset();
      case 10 || 11 || 12:
        _decorationIds = _model.deltaDecorations(_decorationIds, [
          for (var i = 0; i + 1 < numbers.length; i += 2)
            ModelDeltaDecoration(
              range: .fromPositions(
                _model.getPositionAt(
                  numbers[i] % (_model.getValueLength() + 1),
                ),
                _model.getPositionAt(
                  numbers[i + 1] % (_model.getValueLength() + 1),
                ),
              ),
              options: _createOptions(flags[i ~/ 2]),
            ),
        ], ownerId: flags[0] % 3);
      case 13:
        _normalizeHiddenAreas();
        _model.updateOptions(tabSize: 1 + flags[0] % 4);
        changed = _lines.setTabSize(_model.options.tabSize);
        _decorations.reset();
      case 14:
        _normalizeHiddenAreas();
        _column = flags[0] % 3 == 0 ? _column : flags[0] % 14 - 1;
        if (_column == 0) {
          _column = -1;
        }
        _indent = flags[1] % 4;
        changed = _lines.setWrappingSettings(_wrapping);
        _decorations.reset();
      case _:
        _model.setValue(texts.join('\n'));
    }
    if (step['fold'] case final int fold when _model.lineCount > 1) {
      _foldBelowInjectedText(fold);
    }
    return [
      changed,
      [..._events],
      describe((step['probes']! as List<Object?>).cast()),
    ];
  }

  /// Hides a line below one that ends with injected text. The view has the
  /// decorations of the hidden line before that text.
  void _foldBelowInjectedText(int number) {
    final line = 1 + number % (_model.lineCount - 1);
    final column = 1 + number ~/ 1000 % _model.getLineMaxColumn(line + 1);
    _foldIds = _model.deltaDecorations(_foldIds, [
      ModelDeltaDecoration(
        range: Range(line, 1, line, _model.getLineMaxColumn(line)),
        options: ModelDecorationOptions(
          description: 'above',
          after: InjectedTextOptions(content: 'injected' * (1 + number % 4)),
        ),
      ),
      ModelDeltaDecoration(
        range: Range(
          line + 1,
          column,
          line + 1,
          _model.getLineMaxColumn(line + 1),
        ),
        options: ModelDecorationOptions(
          description: 'hidden',
          inlineClassName: 'hidden',
        ),
      ),
    ]);
    _lines.setHiddenAreas([Range(line + 1, 1, line + 1, 1)]);
    _decorations.reset();
  }

  /// When upstream makes its lines anew, it hides others if an edit has moved
  /// the hidden areas over each other or to lines that they do not hide.
  void _normalizeHiddenAreas() =>
      _lines.setHiddenAreas(_lines.getHiddenAreas());

  static ModelDecorationOptions _createOptions(int flags) {
    bool has(int bit) => flags & bit != 0;
    return ModelDecorationOptions(
      description: '$flags',
      isWholeLine: has(1),
      inlineClassName: has(2) ? 'inline' : null,
      className: has(4) ? 'squiggly-error' : null,
      before: has(8) && has(16)
          ? InjectedTextOptions(
              content: has(32) ? 'before' : 'x y',
              inlineClassName: has(64) ? 'injected' : null,
            )
          : null,
      after: has(8) && has(32)
          ? const InjectedTextOptions(content: 'after')
          : null,
      minimap: has(128)
          ? ModelDecorationMinimapOptions(
              color: FixedDecorationColor(EditorColor.red),
              position: .inline,
            )
          : null,
      glyphMarginClassName: has(256) ? 'glyph' : null,
      fontWeight: has(512) && has(1024) ? 'bold' : null,
      beforeContentClassName: has(1024) ? 'content' : null,
      showIfCollapsed: has(2048),
    );
  }

  Object? describe(List<int> probes) {
    final count = _lines.viewLineCount;
    int lineAt(int probe) => 1 + probe % count;
    final lines = [lineAt(probes[0]), lineAt(probes[1])]..sort();
    final [from, to] = lines;
    final needed = [
      for (var i = from; i <= to; i++) (probes[2] >> (i - from) % 8) & 3 != 0,
    ];
    final active = lineAt(probes[3]);
    Range linesRange(int from, int to) => Range(
      from,
      _lines.getViewLineMinColumn(from),
      to,
      _lines.getViewLineMaxColumn(to),
    );
    final range = linesRange(from, to);
    final modelRange = _lines.getDecorationsModelRange(range);
    return [
      _lines.getHiddenAreas().map((range) => '$range').toList(),
      for (var line = 0; line <= count + 1; line++)
        if (_lines is! ViewModelLinesFromModelAsIs || line > 0 && line <= count)
          [
            _lines.getViewLineContent(line),
            _lines.getViewLineLength(line),
            _lines.getViewLineMinColumn(line),
            _lines.getViewLineMaxColumn(line),
            _lines.getViewLineContinuesWithWrappedLine(line),
            _lines.getLineIndentColumn(line),
          ],
      [
        for (final data in _lines.getViewLinesData(from, to, needed))
          data == null ? null : describeViewLine(data),
      ],
      describeViewLine(_lines.getViewLineData(active)),
      _lines.getViewLinesIndentGuides(from, to),
      switch (_lines.getActiveIndentGuide(active, from, to)) {
        (:final startLineNumber, :final endLineNumber, :final indent) => [
          startLineNumber,
          endLineNumber,
          indent,
        ],
      },
      [
        for (final position in [
          null,
          Position(active, 1 + probes[4] % _lines.getViewLineMaxColumn(active)),
        ])
          for (final line in _lines.getViewLinesBracketGuides(
            from,
            to,
            position,
            BracketGuideOptions(
              includeInactive: probes[5] & 1 == 0,
              horizontalGuides:
                  HorizontalGuidesState.values[(probes[5] >> 1) % 3],
              highlightActive: probes[5] & 8 == 0,
            ),
          ))
            [
              for (final guide in line)
                [
                  guide.visibleColumn ?? -1,
                  guide.column ?? -1,
                  guide.className,
                  if (guide.horizontalLine case final horizontalLine?)
                    [horizontalLine.top, horizontalLine.endColumn]
                  else
                    null,
                ],
            ],
      ],
      modelRange == null ? null : '$modelRange',
      [
        for (final flags in [0, probes[6]])
          _describeModelDecorations(
            _lines.getDecorationsInRange(
              range,
              ownerId: flags % 3,
              filterOutValidation: flags & 4 != 0,
              filterFontDecorations: flags & 8 != 0,
              onlyMinimapDecorations: flags & 48 == 16,
              // Upstream forgets it when there are hidden lines inside.
              onlyMarginDecorations: modelRange != null && flags & 48 == 32,
            ),
          ),
      ],
      // The view scrolls by some lines and back.
      for (final last in const [2, 6])
        for (final first in [from, from + 1, from - 1, from + 3, from])
          if (math.max(1, first) case final start when start + last <= count)
            _describeDecorations(
              _decorations.getDecorationsViewportData(
                linesRange(start, start + last),
              ),
            ),
      _describeDecorations(_decorations.getDecorationsOnLine(active)),
      _decorations.getMinimapDecorationsInRange(range).map((decoration) {
        return '${decoration.range}';
      }).toList(),
      _describeConverter(probes),
    ];
  }

  static List<Object?> _describeModelDecorations(
    List<ModelDecoration> decorations,
  ) => [
    for (final ModelDecoration(:id, :ownerId, :range, :options) in decorations)
      [id.split(';')[1], ownerId, '$range', options.description],
  ];

  static Object? _describeDecorations(ViewDecorationsCollection collection) => [
    for (final decoration in collection.decorations)
      ['${decoration.range}', decoration.options.description],
    for (final line in collection.inlineDecorations)
      [
        for (final InlineDecoration(:range, :inlineClassName, :type) in line)
          ['$range', inlineClassName, type.index],
      ],
    collection.hasVariableFonts,
  ];

  Object? _describeConverter(List<int> probes) {
    final modelPositions = [
      for (final probe in probes.take(4))
        _model.getPositionAt(probe % (_model.getValueLength() + 1)),
      const Position(1, 1),
      Position(_model.lineCount + 1, 3),
    ];
    final viewPositions = [
      for (final probe in probes.skip(3))
        Position(probe % (_lines.viewLineCount + 2), probe ~/ 7 % 20),
    ];
    String modelRange(Range range) =>
        '${_converter.convertModelRangeToViewRange(range)}';
    final isAsIs = _lines is ViewModelLinesFromModelAsIs;
    var lastVisible = 0;
    for (var line = 1; line <= _model.lineCount; line++) {
      if (_converter.modelPositionIsVisible(Position(line, 1))) {
        lastVisible = line;
      }
    }
    return [
      for (final (index, position) in modelPositions.indexed)
        [
          _converter.modelPositionIsVisible(position),
          _converter.getModelLineViewLineCount(position.lineNumber),
          if (position.lineNumber <= _model.lineCount)
            _converter.getViewLineNumberOfModelPosition(
              position.lineNumber,
              position.column,
            ),
          for (final affinity in [null, ...PositionAffinity.values])
            [
              '${_converter.convertModelPositionToViewPosition(position, affinity: affinity, allowZeroLineNumber: index.isEven)}',
              // Upstream throws if there is no visible line below.
              if (position.lineNumber <= lastVisible)
                '${_converter.convertModelPositionToViewPosition(position, affinity: affinity, belowHiddenRanges: true)}',
              '${_converter.convertModelRangeToViewRange(.fromPositions(position), affinity: affinity)}',
            ],
          modelRange(.fromPositions(modelPositions[0], position)),
        ],
      for (final (index, position) in viewPositions.indexed)
        [
          '${_converter.convertViewPositionToModelPosition(position)}',
          '${_converter.convertViewRangeToModelRange(.fromPositions(viewPositions[0], position))}',
          '${_converter.validateViewPosition(position, modelPositions[index])}',
          '${_converter.validateViewPosition(position, _converter.convertViewPositionToModelPosition(position))}',
          '${_converter.validateViewRange(.fromPositions(viewPositions[0], position), .fromPositions(modelPositions[0], modelPositions[index]))}',
          if (!isAsIs || _model.isValidRange(.fromPositions(position))) ...[
            _lines.getInjectedTextAt(position)?.content,
            for (final affinity in PositionAffinity.values)
              '${_lines.normalizePosition(position, affinity)}',
          ],
        ],
    ];
  }
}

class _Configuration(@override final ComputedEditorOptions options)
    implements IEditorConfiguration {
  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
