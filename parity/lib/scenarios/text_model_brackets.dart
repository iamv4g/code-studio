import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_impl.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';

import '../scenario.dart';

/// Covers `bracketPairsTree.ts`, `bracketPairsImpl.ts` and
/// `guidesTextModelPart.ts` in a text model that is edited, tokenized and
/// configured between the questions.
///
/// A second part of the same model gives up its tree already for a text with
/// a few characters, so that it also shows the search line by line.
class TextModelBracketsScenario extends Scenario {
  const TextModelBracketsScenario();

  static const _pairs = [
    ['{', '}'], ['{', '}'], ['[', ']'], ['(', ')'], ['(', ')'], //
    ['begin', 'end'], ['if', 'end if'], ['case', 'endcase'],
    ['casez', 'endcase'], ['do', 'end'], ['sequence', 'endsequence'],
    ['{{', '}}'], ['</', '/>'],
  ];

  static const _texts = [
    ...['{', '{', '}', '}', '[', ']', '(', '(', ')', ')', 'a', ' ', '  '],
    ...['{\n', '}\n', '\n  }', '\n}', '\n)', '(\n', '\n    ', '\n\t', '\n'],
    ...['\n', '\n\n', '\r\n', '\r\n  ', 'begin', 'end', 'End', ' if', 'case'],
    ...['casez', 'endcase', 'do', 'sequence', 'endsequence', 'é', '😀'],
    ...['{{', '}}', '/', '/>'],
    // For the tokenizer
    ...['"', '"', '#', '<', '>', '~'],
  ];

  @override
  String get name => 'textModelBrackets';

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max + 1); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static List<Object?> _somePairs(Rng rng) => [
    for (var i = rng.below(5); i > 0; i--) _pairs[rng.below(_pairs.length)],
  ];

  static Map<String, Object?> _configuration(Rng rng) => {
    'brackets': rng.below(8) == 0 ? null : _somePairs(rng),
    'colorized': rng.below(3) == 0 ? _somePairs(rng) : null,
    'offSide': rng.below(3) == 0,
  };

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, rng.below(6) == 0 ? 160 : 30),
    'language': rng.below(3),
    'configurations': [for (var i = 0; i < 3; i++) _configuration(rng)],
    'tabSize': 1 + rng.below(5),
    'indentSize': 1 + rng.below(5),
    'colorized': rng.below(4) > 0,
    'independent': rng.below(2) == 0,
    'maxLength': const [0, 0, 20, 60][rng.below(4)],
    'operations': [
      for (var i = 1 + rng.below(9); i > 0; i--)
        {
          'kind': rng.below(26),
          'offsets': [
            for (var j = 2 * rng.below(4); j > 0; j--) rng.below(1 << 20),
          ],
          'texts': [for (var j = 1 + rng.below(3); j > 0; j--) _text(rng, 3)],
          'flags': rng.below(256),
          'configuration': _configuration(rng),
        },
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    final store = DisposableStore();
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => log.add('unexpected');
    try {
      final configurations = store.add<_Configurations>(_Configurations());
      final registrations = [
        for (final (i, configuration)
            in (input['configurations']! as List<Object?>).indexed)
          store.add<MutableDisposable<IDisposable>>(MutableDisposable())
            ..value = configurations.register(
              'l$i',
              _toConfiguration(configuration),
            ),
      ];
      final tokens = _Tokens();
      for (var i = 0; i < 2; i++) {
        store.add(
          tokenizationRegistry.register(
            'l$i',
            _MarksTokenizer(tokens, outer: i, inner: 1 - i),
          ),
        );
      }
      final model = store.add<TextModel>(
        TextModel(
          source: createTextBufferFactory(input['text']! as String),
          languageId: 'l${input['language']}',
          creationOptions: TextModelCreationOptions(
            tabSize: input['tabSize']! as int,
            indentSize: .new(input['indentSize']! as int),
            insertSpaces: true,
            detectIndentation: false,
            trimAutoWhitespace: false,
            defaultEol: .lf,
            isForSimpleWidget: false,
            largeFileOptimizations: true,
            bracketPairColorizationOptions: (
              enabled: input['colorized']! as bool,
              independentColorPoolPerBracketType: input['independent']! as bool,
            ),
          ),
          undoRedoService: UndoRedoService(
            const _Services(),
            const _Services(),
          ),
          languageService: const _Services(),
          languageConfigurationService: configurations,
        ),
      );
      final limited = store.add<BracketPairsTextModelPart>(
        BracketPairsTextModelPart(
          model,
          configurations,
          maxLengthForTree: input['maxLength']! as int,
        ),
      );
      // Only after the operation, because the part must know of an edit before
      // it reads the tokens.
      final tokenEvents = <ModelTokensChangedEvent>[];
      store
        ..add(model.bracketPairs.onDidChange.listen((_) => log.add('changed')))
        ..add(limited.onDidChange.listen((_) => log.add('limited changed')))
        ..add(
          model.onDidChangeDecorations.listen((_) => log.add('decorations')),
        )
        ..add(model.onDidChangeContent.listen(limited.handleDidChangeContent))
        ..add(model.onDidChangeTokens.listen(tokenEvents.add))
        ..add(model.onDidChangeOptions.listen(limited.handleDidChangeOptions))
        ..add(model.onDidChangeLanguage.listen(limited.handleDidChangeLanguage))
        ..add(
          configurations.onDidChange.listen(
            limited.handleLanguageConfigurationServiceChange,
          ),
        );

      for (final operation in input['operations']! as List<Object?>) {
        operation as Map<String, Object?>;
        final length = model.getValueLength();
        final positions = [
          for (final offset in operation['offsets']! as List<Object?>)
            (offset! as int) % (length + 1),
        ]..sort();
        final flags = operation['flags']! as int;
        final line = 1 + flags % model.lineCount;
        Object? result;
        switch (operation['kind']! as int) {
          case < 7:
            final texts = operation['texts']! as List<Object?>;
            try {
              model.pushEditOperations(null, [
                for (var i = 0; i + 1 < positions.length; i += 2)
                  SingleEditOperation(
                    range: Range.fromPositions(
                      model.getPositionAt(positions[i]),
                      model.getPositionAt(positions[i + 1]),
                    ),
                    text: texts[(i ~/ 2) % texts.length]! as String,
                  ),
              ], (_) => null);
            } on Object {
              // Two of them start in one pair of surrogates.
              result = 'threw';
            }
          case 24 || 25:
            // Puts pairs around the text, more than the parser nests at once.
            final (open, close) = flags.isEven ? ('(', ')') : ('{', '}');
            final count = 60 + flags ~/ 2;
            final end = model.fullModelRange.endPosition;
            model.pushEditOperations(null, [
              SingleEditOperation(
                range: const Range(1, 1, 1, 1),
                text: open * count,
              ),
              SingleEditOperation(
                range: Range.fromPositions(end),
                text: close * count,
              ),
            ], (_) => null);
          case 7:
            model.undo();
          case 8:
            model.setValue(
              (operation['texts']! as List<Object?>).cast<String>().join(),
            );
          case 9:
            model.setLanguage('l${flags % 3}');
          case 10:
            model.updateOptions(
              tabSize: 1 + (flags & 3),
              indentSize: .new(1 + (flags >> 2 & 3)),
              bracketColorizationOptions: (
                enabled: flags & 96 != 0,
                independentColorPoolPerBracketType: flags & 16 != 0,
              ),
            );
          case 11:
            final i = flags % 3;
            registrations[i].value = flags & 64 != 0
                ? null
                : configurations.register(
                    'l$i',
                    _toConfiguration(operation['configuration']),
                  );
          case 12 || 13:
            model.tokenization.forceTokenization(line);
          case 14 || 15:
            model.tokenization.forceTokenization(model.lineCount);
            tokens.background?.backgroundTokenizationFinished();
            limited.handleDidChangeBackgroundTokenizationState();
          default:
            final range = positions.length < 2
                ? model.fullModelRange
                : Range.fromPositions(
                    model.getPositionAt(positions.first),
                    model.getPositionAt(positions.last),
                  );
            result = [
              readBrackets(model.bracketPairs, range, flags),
              readBrackets(limited, range, flags),
              _readColors(model, range),
              readGuides(model, range, flags),
            ];
        }
        tokenEvents
          ..forEach(limited.handleDidChangeTokens)
          ..clear();
        log.add([operation['kind'], result]);
      }
      final range = model.fullModelRange;
      log.addAll([
        readBrackets(model.bracketPairs, range, 0),
        readBrackets(limited, range, 0),
        _readColors(model, range),
        readGuides(model, range, 0),
      ]);
      return log;
    } finally {
      store.dispose();
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

/// The class names of the brackets in [range] and in the whole text.
Object _readColors(TextModel model, Range range) => [
  for (final decorations in [
    model.getDecorationsInRange(range),
    model.getAllDecorations(),
  ])
    [
      for (final ModelDecoration(:id, :range, :options) in decorations)
        [id, '$range', options.inlineClassName],
    ],
];

/// All that [part] tells about the brackets around [range].
Object readBrackets(IBracketPairsTextModelPart part, Range range, int flags) {
  List<Object?> showPair(BracketPairInfo pair) => [
    '${pair.range}',
    '${pair.openingBracketRange}',
    if (pair.closingBracketRange case final range?) '$range' else null,
    pair.nestingLevel,
    pair.nestingLevelOfEqualBracketType,
    pair.openingBracketInfo.bracketText,
    pair.closingBracketInfo?.bracketText,
  ];
  Object? showFound(FoundBracket? found) =>
      found == null ? null : ['${found.range}', found.bracketInfo.bracketText];
  Object? showRanges((Range, Range)? ranges) =>
      ranges == null ? null : ['${ranges.$1}', '${ranges.$2}'];

  final texts = ['{', '}', '(', ')', 'BEGIN', 'end', 'endcase', 'x'];
  return [
    part.getBracketPairsInRange(range).map(showPair).toList(),
    [
      for (final pair
          in part.getBracketPairsInRangeWithMinIndentation(range).toList())
        [...showPair(pair), pair.minVisibleColumnIndentation],
    ],
    [
      for (final bracket
          in part
              .getBracketsInRange(range, onlyColorizedBrackets: flags & 1 != 0)
              .toList())
        [
          '${bracket.range}',
          bracket.nestingLevel,
          bracket.nestingLevelOfEqualBracketType,
          bracket.isInvalid,
        ],
    ],
    for (final position in {range.startPosition, range.endPosition})
      [
        [
          for (final text in texts)
            part.hasUnmatchedClosingBracketAfter(position, text),
        ],
        [
          for (final text in texts)
            if (part.findMatchingBracketUp(text, position) case final range?)
              '$range'
            else
              null,
        ],
        showFound(part.findPrevBracket(position)),
        showFound(part.findNextBracket(position)),
        showRanges(part.findEnclosingBrackets(position)),
        showRanges(part.matchBracket(position)),
      ],
  ];
}

/// All guides in the lines of [range], a line of which is the active one.
Object readGuides(TextModel model, Range range, int flags) {
  final guides = model.guides;
  final Range(:startLineNumber, :endLineNumber) = range;
  final lineNumber = 1 + (flags >> 3) % model.lineCount;
  final active = guides.getActiveIndentGuide(
    lineNumber,
    startLineNumber,
    endLineNumber,
  );
  return [
    guides.getLinesIndentGuides(startLineNumber, endLineNumber),
    [active.startLineNumber, active.endLineNumber, active.indent],
    for (final position in [
      null,
      range.startPosition,
      model.getPositionAt(flags),
    ])
      [
        for (final line in guides.getLinesBracketGuides(
          startLineNumber,
          endLineNumber,
          position,
          BracketGuideOptions(
            includeInactive: flags & 2 == 0,
            horizontalGuides: HorizontalGuidesState.values[(flags >> 2) % 3],
            highlightActive: flags & 16 == 0,
          ),
        ))
          [
            for (final guide in line)
              [
                guide.visibleColumn ?? -1,
                guide.column ?? -1,
                guide.className,
                if (guide.horizontalLine case final line?)
                  [line.top, line.endColumn]
                else
                  null,
                guide.forWrappedLinesAfterColumn ?? -1,
                guide.forWrappedLinesBeforeOrAtColumn ?? -1,
              ],
          ],
      ],
  ];
}

/// Where the tokenizers of this scenario write to in the background.
class _Tokens() implements IBackgroundTokenizer {
  IBackgroundTokenizationStore? background;

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) {}

  @override
  void reportMismatchingTokens(int lineNumber) {}

  @override
  void dispose() => background = null;
}

/// What is open at the end of a line.
class _MarksState({
  final bool isInner = false,
  final bool isString = false,
  final bool isUnbalanced = false,
}) implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) =>
      other is _MarksState &&
      other.isInner == isInner &&
      other.isString == isString &&
      other.isUnbalanced == isUnbalanced;
}

/// Knows strings between quotes, comments behind a number sign, another
/// language between angle brackets, and brackets that are not balanced between
/// tildes. It also starts a token at each `e`, so inside of words.
class _MarksTokenizer(
  final _Tokens _tokens, {
  required final int _outer,
  required final int _inner,
}) implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    _tokens.background = store;
    return _tokens;
  }

  @override
  IState getInitialState() => _MarksState();

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    var _MarksState(:isInner, :isString, :isUnbalanced) = state as _MarksState;
    var isComment = false;
    int metadata() =>
        (isInner ? _inner : _outer) |
        (isComment
                ? StandardTokenType.comment.index
                : isString
                ? StandardTokenType.string.index
                : 0) <<
            kTokenTypeOffset |
        (isUnbalanced ? 0 : kBalancedBracketsMask);
    final tokens = [0, metadata()];
    for (var i = 0; i < line.length; i++) {
      switch (line[i]) {
        case '"':
          isString = !isString;
        case '#':
          isComment = true;
        case '<':
          isInner = true;
        case '>':
          isInner = false;
        case '~':
          isUnbalanced = !isUnbalanced;
        case 'e':
          break;
        default:
          continue;
      }
      tokens.addAll([i, metadata()]);
    }
    return EncodedTokenizationResult(
      .fromList(tokens),
      const [],
      _MarksState(
        isInner: isInner,
        isString: isString,
        isUnbalanced: isUnbalanced,
      ),
    );
  }
}

class const _Services()
    implements
        IDialogService,
        INotificationService,
        ILanguageService,
        ILanguageIdCodec {
  @override
  ILanguageIdCodec get languageIdCodec => this;

  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(math.max(0, int.tryParse(languageId.substring(1)) ?? 0));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';

  @override
  void requestRichLanguageFeatures(String languageId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Configurations()
    extends Disposable
    implements ILanguageConfigurationService {
  this {
    registerDisposable(_registry);
    registerDisposable(_onDidChange);
    registerDisposable(
      _registry.onDidChange.listen(
        (event) => _onDidChange.fire(.new(event.languageId)),
      ),
    );
  }

  final _registry = LanguageConfigurationRegistry();
  final _onDidChange = Emitter<LanguageConfigurationServiceChangeEvent>();

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _onDidChange.event;

  @override
  IDisposable register(
    String languageId,
    LanguageConfiguration configuration, {
    int priority = 0,
  }) => _registry.register(languageId, configuration, priority: priority);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', const .new());
}

LanguageConfiguration _toConfiguration(Object? input) {
  input as Map<String, Object?>;
  List<CharacterPair>? pairs(String name) => switch (input[name]) {
    final List<Object?> pairs => [
      for (final pair in pairs)
        if (pair case [final String open, final String close])
          (open: open, close: close),
    ],
    _ => null,
  };
  return LanguageConfiguration(
    brackets: pairs('brackets'),
    colorizedBracketPairs: pairs('colorized'),
    folding: .new(offSide: input['offSide']! as bool),
  );
}
