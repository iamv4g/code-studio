import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/edit_stack.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/tokens/annotations.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:donaco/src/editor/common/view_model.dart';

import '../scenario.dart';
import 'text_model_brackets.dart';
import 'text_model_tokens.dart';

/// Covers `textModel.ts` with its events in their order, also when a listener
/// throws, edits the text, or disposes of the model.
///
/// It leaves out what depends on the time, the tokenization in
/// the background and that of a view which scrolls, and the deliberate
/// differences of `port/notes/model.md`: the reason given to `edit`,
/// a search in no range at all, a view model that is registered during an event,
/// and an editor that leaves a model that was disposed of.
///
/// Where upstream would put a decoration that moves to another tree at a wrong
/// place, textModel.ts gives it the rule of this port. So this comparison proves
/// nothing about that case: text_model_decorations_test.dart does.
class TextModelScenario extends Scenario {
  const TextModelScenario();

  static const _texts = [
    ...['a', 'b', 'foo', 'A', ' ', '  ', '    ', '\t', '.', '1'],
    ...['\n', '\n', '\n', '\r\n', '\r\n', '\r', '\n    ', '\n\t'],
    ...['😀', '\ud83d', '\ude00', 'é', 'א', '\u2028', '\u2029', '\ufeff'],
    // For the tokenizer
    ...['(', '(', ')', ')', '!'],
    // For the brackets
    ...['{', '{', '}', '}', '[', ']'],
  ];

  static const _patterns = [
    ...['a', 'foo', '.', r'\n', '^', r'$', r'^\s+', r'\w+', r'a\n', '('],
    ...[' ', '\n', '', '(a)(b)?', '😀'],
  ];

  static const _listeners = [
    ...['a', 'a', 'b', 'a emit', 'b emit', 'content', 'content', 'second'],
    ...['decorations', 'options', 'language', 'attached', 'dispose', 'tokens'],
    ...['decorations', 'height', 'font', 'brackets'],
  ];

  static const _actions = [
    ...['throw', 'throw', 'edit', 'push', 'undo', 'setValue', 'unregister'],
    ...['dispose', 'decorate', 'decorate'],
  ];

  @override
  String get name => 'textModel';

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max + 1); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static int _wild(Rng rng) => rng.below(8) == 0
      ? const [-1, 0, 1000, 0x1fffffffffffff][rng.below(4)]
      : 1 + rng.below(6);

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(4) == 0 ? 120 : 24),
    'language': const ['plaintext', 'other', 'words'][rng.below(3)],
    'verifies': rng.below(3) == 0,
    // Enough of them for a tree with several levels, and at times so many that
    // the trees change in one pass
    'start': [
      if (rng.below(2) == 0)
        for (
          var i = rng.below(8) == 0 ? 100 + rng.below(60) : rng.below(30);
          i > 0;
          i--
        )
          [
            rng.below(1 << 20),
            rng.below(6),
            rng.below(8192) & rng.below(8192) & rng.below(8192),
          ],
    ],
    'options': {
      'tabSize': 1 + rng.below(8),
      'indentSize': rng.below(2) == 0 ? null : 1 + rng.below(8),
      'insertSpaces': rng.below(2) == 0,
      'detectIndentation': rng.below(2) == 0,
      'trimAutoWhitespace': rng.below(4) > 0,
      'crlf': rng.below(2) == 0,
      'colorized': rng.below(2) == 0,
      'independent': rng.below(2) == 0,
    },
    // Reading a range in an event keeps it, which could hide a mistake.
    'reads': rng.below(2) == 0,
    'actions': [
      for (var i = rng.below(3); i > 0; i--)
        [
          _listeners[rng.below(_listeners.length)],
          1 + rng.below(4),
          _actions[rng.below(_actions.length)],
        ],
    ],
    'operations': [
      for (var i = 1 + rng.below(rng.below(4) == 0 ? 30 : 9); i > 0; i--)
        {
          'kind': rng.below(60),
          'offsets': [
            for (var j = 2 * rng.below(4); j > 0; j--) rng.below(1 << 20),
          ],
          'wild': [
            if (rng.below(4) == 0) [for (var j = 0; j < 4; j++) _wild(rng)],
          ],
          'texts': [
            for (var j = 1 + rng.below(3); j > 0; j--)
              rng.below(8) == 0 ? null : _text(rng, 3),
          ],
          'flags': rng.below(64),
          'cursors': rng.below(3) == 0
              ? null
              : [for (var j = rng.below(3); j > 0; j--) rng.below(1 << 20)],
          'words': _text(rng, 5),
          // The options of decorations, most of them with few bits
          'decorations': [
            for (var j = 1 + rng.below(3); j > 0; j--)
              rng.below(8192) & rng.below(8192),
          ],
          'pattern': _patterns[rng.below(_patterns.length)],
          // Enough of them to tell a sort that is not stable
          'scopes': [
            if (rng.below(8) == 0)
              for (var j = 80 + rng.below(40); j > 0; j--) rng.below(1 << 20),
          ],
        },
    ],
  };

  @override
  Object? run(Object? input) {
    final log = <Object?>[];
    final store = DisposableStore();
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) =>
        log.add(['unexpected', error is _Thrown]);
    try {
      _run(input! as Map<String, Object?>, log, store);
      return log;
    } finally {
      store.dispose();
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  static void _run(
    Map<String, Object?> input,
    List<Object?> log,
    DisposableStore store,
  ) {
    final configurations = store.add<_Configurations>(_Configurations());
    final options = input['options']! as Map<String, Object?>;
    final services = _Services(log);
    final tokens = _Tokens(log);
    store
      ..add(
        tokenizationRegistry.register(
          'other',
          CommentTokenizer(log, outer: 2, inner: 3),
        ),
      )
      ..add(
        tokenizationRegistry.register(
          'words',
          _WordsTokenizer(
            log,
            tokens,
            backgroundTokenizerShouldOnlyVerifyTokens:
                input['verifies']! as bool,
          ),
        ),
      );
    final model = TextModel(
      source: createTextBufferFactory(input['text']! as String),
      languageId: input['language']! as String,
      creationOptions: TextModelCreationOptions(
        tabSize: options['tabSize']! as int,
        indentSize: switch (options['indentSize'] as int?) {
          null => .tabSize,
          final columns => .new(columns),
        },
        insertSpaces: options['insertSpaces']! as bool,
        detectIndentation: options['detectIndentation']! as bool,
        trimAutoWhitespace: options['trimAutoWhitespace']! as bool,
        defaultEol: options['crlf']! as bool ? .crlf : .lf,
        isForSimpleWidget: false,
        largeFileOptimizations: true,
        bracketPairColorizationOptions: (
          enabled: options['colorized']! as bool,
          independentColorPoolPerBracketType: options['independent']! as bool,
        ),
      ),
      undoRedoService: UndoRedoService(services, services),
      languageService: services,
      languageConfigurationService: configurations,
    );
    store.add<TextModel>(model);

    Object state() => model.isDisposed
        ? 'disposed'
        : [
            model.versionId,
            model.alternativeVersionId,
            model.getValue(),
            model.canUndo,
            model.canRedo,
          ];

    final decorations = _Decorations(model);
    final length = model.getValueLength();
    decorations.ids.addAll(
      model.deltaDecorations(const [], [
        for (final it in input['start']! as List<Object?>)
          if ((it! as List<Object?>).cast<int>() case [
            final raw,
            final size,
            final code,
          ])
            _decoration(
              Range.fromPositions(
                model.getPositionAt(raw % (length + 1)),
                model.getPositionAt(raw % (length + 1) + size),
              ),
              code,
            ),
      ]),
    );
    late final List<IViewModel> viewModels;
    void act(String action) {
      switch (action) {
        case 'throw':
          throw _Thrown();
        case 'edit':
          model.applyEdits(const [
            SingleEditOperation(range: Range(1, 1, 1, 1), text: 'X'),
          ]);
        case 'push':
          model.pushEditOperations(null, const [
            SingleEditOperation(range: Range(1, 1, 1, 2), text: 'Y\n'),
          ], (_) => null);
        case 'undo':
          model.undo();
        case 'setValue':
          model.setValue('new');
        case 'unregister':
          model.unregisterViewModel(viewModels[1]);
        case 'dispose':
          model.dispose();
        case 'decorate':
          decorations.ids.addAll(
            model.deltaDecorations(const [], [
              _decoration(const Range(1, 1, 1, 2), 13),
            ]),
          );
      }
    }

    final counts = <String, int>{};
    void told(String name, Object? event) {
      log.add([
        name,
        event,
        state(),
        if (input['reads']! as bool) ...[
          decorations.ranges(),
          _readTokens(model),
          _readBrackets(model),
        ],
      ]);
      final count = counts[name] = (counts[name] ?? 0) + 1;
      for (final action in input['actions']! as List<Object?>) {
        final [listener, at, what as String] = action! as List<Object?>;
        if (listener == name && at == count) {
          act(what);
        }
      }
    }

    viewModels = [_ViewModel('a', told), _ViewModel('b', told)]
      ..forEach(model.registerViewModel);
    for (final name in ['content', 'second']) {
      store.add(
        model.onDidChangeContent.listen(
          (event) => told(name, _showContentChange(event)),
        ),
      );
    }
    store
      ..add(
        model.onDidChangeDecorations.listen(
          (event) => told('decorations', [
            event.affectsMinimap,
            event.affectsOverviewRuler,
            event.affectsGlyphMargin,
            event.affectsLineNumber,
          ]),
        ),
      )
      ..add(
        model.onDidChangeLineHeight.listen(
          (event) => told('height', [
            for (final change in event.changes)
              [
                change.ownerId,
                _number(change.decorationId),
                change.lineNumber,
                change.lineHeightMultiplier,
              ],
          ]),
        ),
      )
      ..add(
        model.onDidChangeFont.listen(
          (event) => told('font', [
            for (final change in event.changes)
              [change.ownerId, change.lineNumber],
          ]),
        ),
      )
      ..add(
        model.onDidChangeOptions.listen(
          (event) => told('options', [
            event.tabSize,
            event.indentSize,
            event.insertSpaces,
            event.trimAutoWhitespace,
          ]),
        ),
      )
      ..add(
        model.onDidChangeLanguage.listen(
          (event) => told('language', [
            event.oldLanguage,
            event.newLanguage,
            event.source,
          ]),
        ),
      )
      ..add(
        model.onDidChangeLanguageConfiguration.listen(
          (_) => told('configuration', null),
        ),
      )
      ..add(
        model.onDidChangeTokens.listen(
          (event) => told('tokens', [
            event.semanticTokensApplied,
            [
              for (final range in event.ranges)
                [range.fromLineNumber, range.toLineNumber],
            ],
          ]),
        ),
      )
      ..add(
        model.bracketPairs.onDidChange.listen((_) => told('brackets', null)),
      )
      ..add(
        model.onDidChangeAttached.listen(
          (_) => told('attached', model.isAttachedToEditor),
        ),
      )
      ..add(model.onWillDispose.listen((_) => told('dispose', null)));

    for (final operation in input['operations']! as List<Object?>) {
      if (model.isDisposed) {
        break;
      }
      operation as Map<String, Object?>;
      Object? result;
      try {
        result = _Operation(model, operation, decorations, tokens).perform();
      } on Object {
        result = 'threw';
      }
      log.add([operation['kind'], result, state()]);
    }
    log.addAll([
      decorations.ranges(),
      _readTokens(model),
      _readBrackets(model),
    ]);
    if (!model.isDisposed) {
      model.dispose();
    }
    log.add(model.isDisposed);
  }

  static Object _showContentChange(ModelContentChangedEvent event) => [
    [
      for (final change in event.changes)
        [
          '${change.range}',
          change.rangeOffset,
          change.rangeLength,
          change.text,
        ],
    ],
    event.eol,
    event.versionId,
    event.isUndoing,
    event.isRedoing,
    event.isFlush,
    event.isEolChange,
    [for (final reason in event.detailedReasons) reason.source],
    event.detailedReasonsChangeLengths,
  ];
}

class _Thrown implements Exception;

List<String>? _showSelections(List<Selection>? selections) =>
    selections?.map((selection) => '$selection').toList();

List<Object?>? _showInverse(List<ValidEditOperation>? edits) =>
    edits?.map((edit) => ['${edit.range}', edit.text]).toList();

Object? _showMatch(FindMatch? match) =>
    match == null ? null : ['${match.range}', match.matches];

/// One call of the model, with what the input says about it.
class _Operation(
  final TextModel model,
  final Map<String, Object?> input,
  final _Decorations decorations,
  final _Tokens tokens,
) {
  this {
    int offsetOf(Object? raw) => (raw! as int) % (length + 1);
    offsets = (input['offsets']! as List<Object?>).map(offsetOf).toList()
      ..sort();
    ranges = [
      for (var i = 0; i + 1 < offsets.length; i += 2)
        Range.fromPositions(
          model.getPositionAt(offsets[i]),
          model.getPositionAt(offsets[i + 1]),
        ),
    ];
    wild = [
      for (final range in input['wild']! as List<Object?>)
        if ((range! as List<Object?>).cast<int>() case [
          final a,
          final b,
          final c,
          final d,
        ])
          Range(a, b, c, d),
    ];
    cursors = (input['cursors'] as List<Object?>?)?.map((raw) {
      final Position(:lineNumber, :column) = model.getPositionAt(offsetOf(raw));
      return Selection(lineNumber, 1, lineNumber, column);
    }).toList();
    lineNumber = 1 + offsets.length % model.lineCount;
  }

  late final int length = model.getValueLength();

  late final List<int> offsets;

  /// Ranges in the text, one behind the other.
  late final List<Range> ranges;

  /// Ranges that can be outside of the text.
  late final List<Range> wild;
  late final List<Selection>? cursors;

  late final List<Range> allRanges = [...wild, ...ranges];
  late final List<String?> texts = (input['texts']! as List<Object?>).cast();
  late final flags = input['flags']! as int;
  late final words = input['words']! as String;

  bool has(int bit) => flags & bit != 0;

  List<SingleEditOperation> get edits => [
    for (final (i, range) in allRanges.indexed)
      SingleEditOperation(
        range: range,
        text: texts[i % texts.length],
        forceMoveMarkers: has(1),
        isAutoWhitespaceEdit: has(2),
      ),
  ];

  EndOfLineSequence get eol => has(1) ? .crlf : .lf;

  Object? perform() {
    switch (input['kind']! as int) {
      case 0:
        return _showInverse(model.applyEdits(edits, computeUndoEdits: true));
      case 1:
        return _showInverse(model.applyEdits(edits));
      case 2 || 3 || 4 || 5:
        return _push();
      case 6:
        model.edit(
          TextEdit([
            for (final (i, range) in ranges.indexed)
              TextReplacement(range, texts[i % texts.length] ?? ''),
          ]),
        );
      case 7:
        model.pushStackElement();
      case 8:
        model.popStackElement();
      case 9 || 10 || 11:
        model.undo();
      case 12 || 13:
        model.redo();
      case 14:
        model.setValue(words);
      case 15:
        model.setValueFromSnapshot(_Snapshot([words, texts[0] ?? '']));
      case 16:
        model.setEol(eol);
      case 17:
        model.pushEol(eol);
      case 18:
        return _updateOptions();
      case 19:
        model.detectIndentation(
          defaultInsertSpaces: has(1),
          defaultTabSize: 1 + (flags >> 1),
        );
      case 20:
        final view = model.onBeforeAttached();
        final during = [model.isAttachedToEditor, model.attachedEditorCount];
        if (model.isDisposed) {
          // Upstream throws then, and the port does nothing.
          return during;
        }
        model.onBeforeDetached(view);
        return [during, model.isAttachedToEditor, model.attachedEditorCount];
      case 21:
        model.setLanguage(
          const ['plaintext', 'other', 'words'][flags % 3],
          has(8) ? words : null,
        );
        return model.languageId;
      case 22:
        model.removeUnusualLineTerminators(cursors);
      case 23:
        model.overwriteAlternativeVersionId(flags);
      case 24:
        model.overwriteVersionId(model.versionId + flags);
      case 25:
        return [
          ...allRanges.map(_readRange),
          for (final range in allRanges) ...[
            _readPosition(range.startPosition),
            _readPosition(range.endPosition),
          ],
        ];
      case 26:
        return _readAll();
      case 27:
        tokenizationRegistry.handleChange([
          has(1) ? 'plaintext' : 'other',
          'words',
        ]);
      case 28 || 29:
        return _find();
      case 30 || 31 || 32:
        final all = decorations.ids.length;
        // With many of them all but a few, or a few
        final count = all >= 100 && has(8) ? all - flags : flags % (all + 1);
        final old = decorations.ids.take(count).toList();
        decorations.ids.removeRange(0, count);
        final fresh = [
          ...allRanges,
          if (all >= 100 && has(4))
            for (final id in old.reversed) ?model.getDecorationRange(id),
        ];
        // An id can be there twice, and one can be gone.
        decorations.ids.addAll(
          model.deltaDecorations(
            [...old, if (has(1)) ...old.take(1), if (has(2)) 'none'],
            [
              for (final (i, range) in fresh.indexed)
                _decoration(range, codes[i % codes.length]),
            ],
            ownerId: owner,
          ),
        );
      case 33 || 34 || 35:
        return _changeDecorations();
      case 36:
        final range = allRanges.firstOrNull;
        final tracked = decorations.tracked = model.setTrackedRange(
          decorations.tracked,
          range,
          TrackedRangeStickiness.values[flags % 4],
        );
        return tracked == null ? null : '${model.getTrackedRange(tracked)}';
      case 37:
        model.removeAllDecorationsWithOwnerId(1 + flags % 2);
      case 38:
        return _moveDecorations();
      case >= 42 && <= 56:
        return _useTokens();
      case >= 57:
        final range = ranges.firstOrNull ?? model.fullModelRange;
        return [
          readBrackets(model.bracketPairs, range, flags),
          readGuides(model, range, flags),
        ];
      default:
        return _readDecorations();
    }
    return null;
  }

  late final List<int> codes = (input['decorations']! as List<Object?>).cast();
  late final int owner = flags % 3;

  Object? _changeDecorations() => model.changeDecorations((accessor) {
    final ids = decorations.ids;
    final range = allRanges.firstOrNull ?? const Range(1, 1, 1, 2);
    if (ids.isNotEmpty) {
      final id = ids[flags % ids.length];
      if (has(1)) {
        accessor.changeDecoration(id, range);
      }
      if (has(2)) {
        accessor.changeDecorationOptions(id, _options(codes.first));
      }
      if (has(4)) {
        accessor.removeDecoration(id);
      }
    }
    if (has(8)) {
      ids.add(accessor.addDecoration(range, _options(codes.last)));
    }
    if (has(16) && has(1)) {
      throw _Thrown();
    }
    return ids.length;
  }, ownerId: owner);

  /// Moves decorations to another tree between two edits before them.
  Object? _moveDecorations() {
    const first = SingleEditOperation(range: Range(1, 1, 1, 1), text: 'x\n');
    final ids = decorations.ids;
    model
      ..applyEdits(const [first])
      ..changeDecorations((accessor) {
        for (var i = ids.length; i-- > 0;) {
          if ((i + flags) % 3 == 0) {
            accessor.changeDecorationOptions(
              ids[i],
              _options(codes[i % codes.length] ^ (has(8) ? 1 : 16)),
            );
          }
        }
      }, ownerId: owner)
      ..applyEdits(const [first]);
    return decorations.ranges();
  }

  Object _readDecorations() {
    List<Object?> show(List<ModelDecoration> decorations) => [
      for (final ModelDecoration(:id, :ownerId, :range, :options)
          in decorations)
        [
          _number(id),
          ownerId,
          '$range',
          options.description,
          options.lineHeight,
          options.affectsFont,
          options.inlineClassName,
        ],
    ];
    final range = allRanges.firstOrNull ?? model.fullModelRange;
    final Range(:startLineNumber, :endLineNumber) = range;
    // The first query can have a listener that changes the text.
    Range valid() => model.validateRange(range);
    return [
      show(
        model.getDecorationsInRange(
          range,
          ownerId: owner,
          filterOutValidation: has(8),
          filterFontDecorations: has(16),
          onlyMinimapDecorations: has(4),
          onlyMarginDecorations: has(32),
        ),
      ),
      show(
        model.getLinesDecorations(
          startLineNumber,
          endLineNumber,
          ownerId: owner,
          filterOutValidation: has(8),
          filterFontDecorations: has(16),
        ),
      ),
      show(model.getLineDecorations(startLineNumber, ownerId: owner)),
      show(
        model.getAllDecorations(
          ownerId: owner,
          filterOutValidation: has(8),
          filterFontDecorations: has(16),
        ),
      ),
      show(model.getAllMarginDecorations(ownerId: owner)),
      show(
        model.getOverviewRulerDecorations(
          ownerId: owner,
          filterOutValidation: has(8),
          filterFontDecorations: has(16),
        ),
      ),
      show(model.getInjectedTextDecorations(ownerId: owner)),
      show(model.getCustomLineHeightsDecorations(ownerId: owner)),
      show(model.getCustomLineHeightsDecorationsInRange(range, ownerId: owner)),
      show(model.getFontDecorationsInRange(valid(), ownerId: owner)),
      [
        for (final text in model.getLineInjectedText(
          valid().startLineNumber,
          ownerId: owner,
        ))
          [
            text.ownerId,
            text.lineNumber,
            text.column,
            text.options.content,
            text.order,
          ],
      ],
    ];
  }

  late final int lineNumber;

  /// Those of [ranges] that are in one line
  late final semantic = [
    for (final (i, range)
        in ranges
            .where(
              (range) =>
                  !range.isEmpty &&
                  range.startLineNumber == range.endLineNumber,
            )
            .indexed)
      SparseMultilineTokens(
        range.startLineNumber,
        .fromList([
          0,
          range.startColumn - 1,
          range.endColumn - 1,
          (i + 1) << 15 | 0x10,
        ]),
      ),
  ];

  Object? _useTokens() {
    final tokenization = model.tokenization;
    switch (input['kind']! as int) {
      case 42 || 43:
        tokenization.forceTokenization(lineNumber);
      case 44:
        tokenization.tokenizeIfCheap(lineNumber);
      case 45:
        return [
          tokenization.hasTokens,
          tokenization.backgroundTokenizationState.index,
          tokenization.hasCompleteSemanticTokens,
          tokenization.hasSomeSemanticTokens,
          [
            for (var line = 1; line <= model.lineCount; line++)
              [
                tokenization.hasAccurateTokensForLine(line),
                tokenization.isCheapToTokenize(line),
              ],
          ],
          _readTokens(model),
        ];
      case 46:
        return tokenization
            .getTokenTypeIfInsertingCharacter(
              lineNumber,
              1 + (flags >> 2),
              has(1) ? '(' : 'x',
            )
            .index;
      case 47:
        return tokenization
            .tokenizeLinesAt(lineNumber, [for (final text in texts) text ?? ''])
            ?.map(showTokens)
            .toList();
      case 48:
        tokenization.setSemanticTokens(
          has(4) ? null : semantic,
          isComplete: has(1),
        );
      case 49:
        tokenization.setPartialSemanticTokens(
          Range.fromPositions(
            model.getPositionAt(offsets.firstOrNull ?? 0),
            model.getPositionAt(offsets.lastOrNull ?? length),
          ),
          semantic,
        );
      case 50:
        tokenization.resetTokenization();
      case 51:
        (tokens.view ??= model.onBeforeAttached()).setVisibleLines([
          (
            startLineNumber: lineNumber,
            endLineNumber: lineNumber + (flags >> 4),
          ),
        ], stabilized: !has(4));
      case 52:
        if (tokens.view case final view?) {
          model.onBeforeDetached(view);
          tokens.view = null;
        }
      case 53:
        final builder = ContiguousMultilineTokensBuilder();
        for (
          var line = lineNumber;
          line <= math.min(model.lineCount, lineNumber + 2);
          line++
        ) {
          builder.add(
            line,
            .fromList([
              ...[1, 2],
              ...[model.getLineLength(line), (flags >> 3) << 15 | 3],
            ]),
          );
        }
        tokens.background?.setTokens(builder.finalize());
      case 54:
        tokens.background?.setEndState(lineNumber, CommentState(has(1), 0));
        if (has(4)) {
          tokens.background?.backgroundTokenizationFinished();
        }
      default:
        tokens.background?.setFontInfo(AnnotationsUpdate(_fonts()));
    }
    return null;
  }

  List<Annotation<FontTokenOption?>> _fonts() => [
    for (final (i, range)
        in ranges
            .map(
              (range) => OffsetRange(
                model.getOffsetAt(range.startPosition),
                model.getOffsetAt(range.endPosition),
              ),
            )
            // Two positions around the middle of a line ending are one offset.
            .where((range) => !range.isEmpty)
            .indexed)
      Annotation(range, switch (flags + i) {
        final code when code % 4 == 0 => null,
        final code => FontTokenOption(
          fontFamily: code & 4 != 0 ? ' Fira Code, serif' : null,
          fontSizeMultiplier: code & 8 != 0
              ? 1.5
              : code & 16 != 0
              ? 2
              : null,
          lineHeightMultiplier: code & 1 != 0 ? 2 : null,
        ),
      }),
  ];

  Object _push() {
    List<Object?>? inverse;
    final selections = model.pushEditOperations(
      cursors,
      edits,
      has(4)
          ? null
          : (operations) {
              if (has(32) && has(1)) {
                throw _Thrown();
              }
              inverse = _showInverse(operations);
              return has(8)
                  ? cursors
                  : [
                      for (final ValidEditOperation(:range) in operations)
                        Selection(
                          range.endLineNumber,
                          range.endColumn,
                          range.startLineNumber,
                          range.startColumn,
                        ),
                    ];
            },
      group: has(16) ? UndoRedoGroup() : null,
    );
    return [_showSelections(selections), inverse];
  }

  Object _updateOptions() {
    model.updateOptions(
      tabSize: has(1) ? 1 + (flags >> 3) : null,
      indentSize: !has(2)
          ? null
          : has(8)
          ? .tabSize
          : .new(1 + (flags >> 4)),
      insertSpaces: has(4) ? has(8) : null,
      trimAutoWhitespace: has(16) ? has(8) : null,
      bracketColorizationOptions: has(32)
          ? (enabled: has(1), independentColorPoolPerBracketType: has(2))
          : null,
    );
    final options = model.options;
    final formatting = model.formattingOptions;
    return [
      options.tabSize,
      options.indentSize,
      options.originalIndentSize == .tabSize,
      options.insertSpaces,
      options.trimAutoWhitespace,
      options.defaultEol == .lf ? 1 : 2,
      formatting.tabSize,
      formatting.insertSpaces,
    ];
  }

  Object _readRange(Range range) => [
    for (final eol in const <EndOfLinePreference>[.textDefined, .lf, .crlf])
      [
        model.getValueInRange(range, eol),
        model.getValueLengthInRange(range, eol),
        model.getCharacterCountInRange(range, eol),
      ],
    '${model.validateRange(range)}',
    model.isValidRange(range),
    '${model.modifyPosition(range.startPosition, flags - 16)}',
  ];

  Object _readPosition(Position position) {
    final valid = model.validatePosition(position);
    List<Object?>? show(WordAtPosition? word) =>
        word == null ? null : [word.word, word.startColumn, word.endColumn];
    return [
      '$valid',
      model.getOffsetAt(position),
      '${model.getPositionAt(position.column)}',
      show(model.getWordAtPosition(position)),
      show(model.getWordUntilPosition(position)),
      model.getLanguageIdAtPosition(valid.lineNumber, valid.column),
    ];
  }

  Object _readAll() {
    final snapshot = model.createSnapshot(preserveBom: has(1));
    return [
      [
        for (var line = 1; line <= model.lineCount; line++)
          [
            model.getLineContent(line),
            model.getLineLength(line),
            model.getLineMinColumn(line),
            model.getLineMaxColumn(line),
            model.getLineFirstNonWhitespaceColumn(line),
            model.getLineLastNonWhitespaceColumn(line),
            model.getLineIndentColumn(line),
          ],
      ],
      model.getLinesContent(),
      model.eol,
      model.endOfLineSequence == .lf ? 0 : 1,
      '${model.fullModelRange}',
      snapshot.read(),
      snapshot.read(),
      model.getValue(eol: .crlf, preserveBom: true),
      model.getValueLength(eol: .lf, preserveBom: true),
      model.normalizeIndentation(words),
      model.mightContainRtl,
      model.mightContainNonBasicAscii,
      model.mightContainUnusualLineTerminators,
      model.isDominatedByLongLines(),
      model.isTooLargeForSyncing,
      model.isTooLargeForTokenization,
      model.isTooLargeForHeapOperation,
      model.equalsTextBuffer(model.textBuffer),
    ];
  }

  Object _find() {
    final pattern = input['pattern']! as String;
    final start = allRanges.firstOrNull?.startPosition ?? const Position(1, 1);
    final wordSeparators = has(4) ? ' .' : null;
    Position positionOf(Object? offset) =>
        model.getPositionAt((offset! as int) % (length + 1));
    final offsets = input['scopes']! as List<Object?>;
    final scopes = [
      ...allRanges,
      for (var i = 0; i + 1 < offsets.length; i += 2)
        Range.fromPositions(positionOf(offsets[i]), positionOf(offsets[i + 1])),
    ];
    return [
      model
          .findMatches(
            pattern,
            searchScope: has(16) || scopes.isEmpty ? null : scopes,
            isRegex: has(1),
            matchCase: has(2),
            wordSeparators: wordSeparators,
            captureMatches: has(8),
            limitResultCount: 1 + flags % 7,
          )
          .map(_showMatch)
          .toList(),
      _showMatch(
        model.findNextMatch(
          pattern,
          start,
          isRegex: has(1),
          matchCase: has(2),
          wordSeparators: wordSeparators,
          captureMatches: has(8),
        ),
      ),
      _showMatch(
        model.findPreviousMatch(
          pattern,
          start,
          isRegex: has(1),
          matchCase: has(2),
          wordSeparators: wordSeparators,
          captureMatches: has(8),
        ),
      ),
    ];
  }
}

/// The decorations that the calls have made so far.
class _Decorations(final TextModel _model) {
  final ids = <String>[];
  String? tracked;

  /// Null for a model that has been disposed of, where upstream may throw.
  List<String>? ranges() => _model.isDisposed
      ? null
      : [for (final id in ids) '${_model.getDecorationRange(id)}'];
}

/// The number of a decoration in its model, without that of the model. The
/// fonts of tokens are counted over all models, and a bracket has no number.
Object _number(String id) => id.startsWith('tokenization-font-')
    ? 'font'
    : id.startsWith('bracket')
    ? id
    : int.parse(id.split(';').last);

List<Object?>? _readTokens(TextModel model) => model.isDisposed
    ? null
    : [
        for (var line = 1; line <= model.lineCount; line++)
          showTokens(model.tokenization.getLineTokens(line)),
      ];

Object? _readBrackets(TextModel model) {
  if (model.isDisposed) {
    return null;
  }
  try {
    return readBrackets(model.bracketPairs, model.fullModelRange, 0);
  } on Object {
    // A listener of the brackets can dispose of the model meanwhile.
    return 'threw';
  }
}

/// What the calls hold on to for the tokens, with the background tokenizer of
/// the language `words`.
class _Tokens(final List<Object?> _log) implements IBackgroundTokenizer {
  /// Where the background tokenizer writes to, as long as it is there.
  IBackgroundTokenizationStore? background;
  IAttachedView? view;

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) =>
      _log.add(['requested', startLineNumber, endLineNumberExclusive]);

  @override
  void reportMismatchingTokens(int lineNumber) =>
      _log.add(['mismatch', lineNumber]);

  @override
  void dispose() {
    _log.add('gone');
    background = null;
  }
}

/// The language `other` is tokenized by the model itself, `words` also has a
/// tokenizer in the background.
class _WordsTokenizer(
  super._log,
  final _Tokens _tokens, {
  @override required final bool backgroundTokenizerShouldOnlyVerifyTokens,
}) extends CommentTokenizer {
  this : super(outer: 3, inner: 2);

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    _tokens._log.add('create');
    _tokens.background = store;
    return _tokens;
  }
}

ModelDeltaDecoration _decoration(Range range, int code) =>
    ModelDeltaDecoration(range: range, options: _options(code));

ModelDecorationOptions _options(int code) {
  bool has(int bit) => code & bit != 0;
  final color = FixedDecorationColor(EditorColor.red);
  return ModelDecorationOptions(
    description: '$code',
    after: has(1) ? const InjectedTextOptions(content: 'after') : null,
    before: has(2) ? const InjectedTextOptions(content: 'before') : null,
    lineHeight: has(4) ? 1.5 : null,
    fontFamily: has(8) ? 'serif' : null,
    overviewRuler: has(16) ? .new(color: color) : null,
    minimap: has(32) ? .new(color: color, position: .inline) : null,
    glyphMarginClassName: has(64) ? 'glyph' : null,
    lineNumberClassName: has(128) ? 'number' : null,
    showIfCollapsed: has(256),
    collapseOnReplaceEdit: has(512),
    className: has(1024) ? 'squiggly-error' : 'other',
    stickiness: TrackedRangeStickiness.values[code >> 11],
  );
}

class _ViewModel(
  final String _name,
  final void Function(String name, Object? event) _told,
) implements IViewModel {
  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    if (event is ModelInjectedTextChangedEvent) {
      _told(_name, [
        for (final change in event.changes)
          [change.lineNumber, change.lineNumberPostEdit],
      ]);
      return;
    }
    final raw =
        (event as InternalModelContentChangeEvent).rawContentChangedEvent;
    _told(_name, [
      [
        for (final change in raw.changes)
          switch (change) {
            ModelRawFlush() => 'flush',
            ModelRawEolChanged() => 'eol',
            ModelRawLineChanged() => [
              'changed',
              change.lineNumber,
              change.lineNumberPostEdit,
            ],
            ModelRawLinesDeleted() => [
              'deleted',
              change.fromLineNumber,
              change.toLineNumber,
              change.lastUntouchedLinePostEdit,
            ],
            ModelRawLinesInserted() => [
              'inserted',
              change.fromLineNumber,
              change.fromLineNumberPostEdit,
              change.count,
            ],
          },
      ],
      raw.versionId,
      raw.isUndoing,
      raw.isRedoing,
      _showSelections(raw.resultingSelection),
    ]);
  }

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _told(
        '$_name emit',
        event is InternalModelContentChangeEvent
            ? event.contentChangedEvent.versionId
            : null,
      );
}

class _Snapshot(final List<String> _parts) implements ITextSnapshot {
  @override
  String? read() => _parts.isEmpty ? null : _parts.removeAt(0);
}

/// Covers what the text model does for somebody who types: one character after
/// the other, with an input method that replaces the end of the typed text,
/// with characters deleted, and undone in the middle.
///
/// [TextModelScenario] seldom has two edits at one place. Here most are, because
/// the port collects such text and joins it when somebody reads it.
///
/// In one input of twenty some of the texts are long, because the port keeps a
/// long text of basic ASCII for an undo with fewer bytes than upstream. There the
/// size of an undo step is asked for but not compared.
class TypingScenario extends Scenario {
  const TypingScenario();

  /// Beside ASCII: Vietnamese, pairs and halves of surrogates, characters from
  /// right to left and some next to them, and line endings, usual and unusual.
  static const _texts = [
    ...['a', 'b', 'e', 'o', 'x', ' ', 'foo', '', '\t', '\x7f', '\x00'],
    ...['ê', 'ế', 'ộ', 'đ', 'ư', 'e\u0302', '\u00a0', '\u0900', '漢'],
    ...['😀', '\ud83d', '\ude00', '\u{10800}', '\ud802', '\ud83b\ude00'],
    ...['א', 'ا', '\u05be', '\u05bd', '\u08c9', '\u08ca', '\u200f'],
    ...['\u200e', '\ufb1d', '\ufb1c', '\ufefc', '\u{1e800}', '\u{10c00}'],
    ...['\n', '\r\n', '\r', '\u2028', '\u2029', '\u2027', '\u0085'],
  ];

  @override
  String get name => 'typing';

  static String _text(Rng rng, int max, int kinds) =>
      [for (var i = rng.below(max + 1); i > 0; i--) _texts[rng.below(kinds)]]
          .join();

  /// Around the 256 characters from which on the port keeps a text in another
  /// way, or longer, and sometimes with another character near its end. Not
  /// often, because one such character counts for all that is joined with it.
  static String _longText(Rng rng) => [
    ('\tif (a > 1) { ~ }\n' * 60).substring(
      0,
      rng.below(3) == 0 ? 300 + rng.below(700) : 250 + rng.below(12),
    ),
    if (rng.below(6) == 0) ...[_texts[rng.below(_texts.length)], 'z'],
  ].join();

  @override
  Object? generate(Rng rng) {
    final isLong = rng.below(20) == 0;
    // Often only the first texts, so that a flag of the text stays unset.
    final kinds = isLong && rng.below(4) > 0
        ? 8
        : [8, 11, 20, _texts.length][rng.below(4)];
    final text = _text(rng, 12, rng.below(3) == 0 ? _texts.length : kinds);
    return {
      // The buffer does not know of half a pair at the end of the file.
      'text': switch (rng.below(6)) {
        0 => '$text\ud83d',
        1 => '$text\ud83d${_text(rng, 4, kinds)}',
        _ => text,
      },
      'crlf': rng.below(3) == 0,
      'isLong': isLong,
      'operations': [
        for (var i = 1 + rng.below(40); i > 0; i--)
          [
            // Often a new undo step, so that not all is joined
            isLong && rng.below(6) == 0 ? 23 : rng.below(32),
            rng.below(1 << 20),
            isLong && rng.below(4) == 0 ? rng.below(400) : rng.below(4),
            isLong && rng.below(4) == 0
                ? _longText(rng)
                : _text(rng, 1 + rng.below(2), kinds),
            rng.below(4) == 0,
          ],
      ],
    };
  }

  @override
  Object? run(Object? input) {
    final log = <Object?>[];
    final previous = errorHandler.unexpectedErrorHandler;
    // An undo can fail, in upstream too.
    errorHandler.unexpectedErrorHandler = (_, _) => log.add('unexpected');
    try {
      _type(input! as Map<String, Object?>, log);
      return log;
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  static void _type(Map<String, Object?> input, List<Object?> log) {
    final services = _Services(log);
    final undoRedo = UndoRedoService(services, services);
    final configurations = _Configurations();
    final model = TextModel(
      source: createTextBufferFactory(input['text']! as String),
      languageId: 'plaintext',
      creationOptions: TextModelCreationOptions(
        tabSize: 4,
        indentSize: .tabSize,
        insertSpaces: true,
        detectIndentation: false,
        trimAutoWhitespace: true,
        defaultEol: input['crlf']! as bool ? .crlf : .lf,
        isForSimpleWidget: false,
        largeFileOptimizations: true,
        bracketPairColorizationOptions: const (
          enabled: false,
          independentColorPoolPerBracketType: false,
        ),
      ),
      undoRedoService: undoRedo,
      languageService: services,
      languageConfigurationService: configurations,
    );
    List<EditStackElement> elements() =>
        undoRedo.getElements(model.uri).past.cast<EditStackElement>();
    var cursor = model.getValueLength();

    String? edit(List<(int, int, String)> edits) {
      final position = Selection.fromPositions(model.getPositionAt(cursor));
      String? shown;
      final after = model.pushEditOperations(
        [position],
        [
          for (final (start, end, text) in edits)
            SingleEditOperation(
              range: Range.fromPositions(
                model.getPositionAt(start),
                model.getPositionAt(end),
              ),
              text: text,
              forceMoveMarkers: true,
            ),
        ],
        (inverse) {
          shown = [for (final it in inverse) '${it.range} ${it.text}'].join();
          return [Selection.fromPositions(inverse.last.range.endPosition)];
        },
      );
      cursor = model.getOffsetAt(after!.single.position);
      return shown;
    }

    Object? perform(int kind, int place, int count, String text) {
      final length = model.getValueLength();
      cursor = math.min(cursor, length);
      final before = math.max(0, cursor - count);
      switch (kind) {
        case < 12:
          return edit([(cursor, cursor, text)]);
        case < 17:
          return edit([(before, cursor, text)]);
        case < 19:
          return edit([(before, cursor, '')]);
        case 19:
          return edit([(cursor, math.min(cursor + count, length), text)]);
        case 20:
          final start = place % (length + 1);
          return edit([(start, math.min(start + count, length), text)]);
        case 21:
          return edit([
            (cursor ~/ 2, cursor ~/ 2, count == 0 ? '' : text),
            (cursor, cursor, text),
          ]);
        case 22:
          cursor = place % (length + 1);
        case 23:
          model.pushStackElement();
        case 24:
          model.popStackElement();
        case 25 || 26:
          model.undo();
        case 27:
          model.redo();
        case 28:
          return elements().join('; ');
        case 29:
          final size = elements().lastOrNull?.heapSize(model.uri);
          return input['isLong']! as bool ? null : size;
        case 30:
          final line = model.getPositionAt(cursor).lineNumber;
          return [
            '${model.validatePosition(model.getPositionAt(cursor))}',
            model.getLineContent(line),
          ];
        case _:
          model.pushEol(count.isEven ? .lf : .crlf);
      }
      return null;
    }

    List<Object?> state() => [
      model.versionId,
      model.alternativeVersionId,
      model.getValueLength(),
      model.mightContainRtl,
      model.mightContainUnusualLineTerminators,
      model.mightContainNonBasicAscii,
      model.canUndo,
      model.canRedo,
    ];
    log.add(state());
    for (final operation in input['operations']! as List<Object?>) {
      final [
        kind as int,
        place as int,
        count as int,
        text as String,
        reads as bool,
      ] = operation! as List<Object?>;
      log.add([
        kind,
        perform(kind, place, count, text),
        state(),
        // To read the text always would join it always.
        if (reads) model.getValue(),
      ]);
    }
    log.add([model.getValue(), elements().join('; ')]);
    while (model.canUndo) {
      model.undo();
      log.add(model.getValue());
    }
    while (model.canRedo) {
      model.redo();
      log.add(model.getValue());
    }
    model.dispose();
    configurations.dispose();
  }
}

/// Writes down what the model asks of the languages and tells the user.
class _Services(final List<Object?> _log)
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  static const _languages = ['null', 'plaintext', 'other', 'words'];

  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(math.max(0, _languages.indexOf(languageId)));

  @override
  String decodeLanguageId(LanguageId languageId) =>
      _languages[languageId.value];

  @override
  void requestRichLanguageFeatures(String languageId) =>
      _log.add(['request', languageId]);

  @override
  void warn(String message) => _log.add('warn');

  @override
  void error(Object error) => _log.add('error');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Has brackets for two languages, and a pattern of its own for the words of the
/// language `words`.
class _Configurations()
    extends Disposable
    implements ILanguageConfigurationService {
  this {
    registerDisposable(_registry);
    registerDisposable(
      _registry.register(
        'words',
        LanguageConfiguration(
          wordPattern: RegExp('[a-z.]+'),
          brackets: const [
            (open: '{', close: '}'),
            (open: '[', close: ']'),
            (open: '(', close: ')'),
          ],
        ),
      ),
    );
    registerDisposable(
      _registry.register(
        'other',
        const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
      ),
    );
  }

  final _registry = LanguageConfigurationRegistry();

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => .none;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', const .new());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
