import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_layout/line_decorations.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `inlineDecorations.ts` for the decorations of the text,
/// `viewModelDecoration.ts` and `lineDecorations.ts`, in a view that wraps the
/// lines.
class ViewDecorationsScenario extends Scenario {
  const ViewDecorationsScenario();

  /// `#` starts a comment and `"` a string, each up to the next one.
  static const _texts = [
    ...['a', 'b', 'cd', ' ', 'é', '😀', '😀', '\ud83d', 'ế', '漢'],
    ...['#', '#', '"', '"', '\n', '\n', '\n'],
  ];

  static const _classes = ['a', 'b', 'c'];

  @override
  String get name => 'viewDecorations';

  static String? _class(Rng rng) =>
      rng.below(2) == 0 ? null : _classes[rng.below(_classes.length)];

  static Map<String, Object?> _decoration(Rng rng) => {
    'id': rng.below(6),
    'from': rng.below(1000000),
    'to': rng.below(1000000),
    'inline': _class(rng),
    'before': _class(rng),
    'after': _class(rng),
    'flags': rng.below(32),
  };

  @override
  Object? generate(Rng rng) => {
    'text': [
      for (var i = rng.below(24); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join(),
    'width': 1 + rng.below(8),
    'indent': rng.below(3),
    'steps': [
      for (var i = 1 + rng.below(4); i > 0; i--)
        {
          'reset': rng.below(2) == 0,
          'decorations': [
            for (var i = rng.below(5); i > 0; i--) _decoration(rng),
          ],
          'from': rng.below(1000),
          'to': rng.below(1000),
          'minimap': rng.below(4) == 0,
        },
    ],
    'lineDecorations': [
      for (var i = rng.below(7); i > 0; i--)
        [
          1 + rng.below(9),
          rng.below(5),
          _classes[rng.below(_classes.length)],
          rng.below(5),
        ],
    ],
    'cut': [rng.below(8), rng.below(8)],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['text']! as String;
    final registration = tokenizationRegistry.register(
      'plaintext',
      const CommentTokenizer(),
    );
    final model = createModel(
      text,
      Configurations(const LanguageConfiguration()),
    );
    try {
      model.tokenization.forceTokenization(model.lineCount);
      return [
        _runSteps(model, input),
        _runLineDecorations(model.getLineContent(1), input),
      ];
    } finally {
      model.dispose();
      registration.dispose();
    }
  }

  static Object? _runSteps(TextModel model, Map<String, Object?> input) {
    final view = _View(model, input['width']! as int, input['indent']! as int);
    var decorations = <ModelDecoration>[];
    final reads = <Object?>[];
    final computer = InlineModelDecorationsComputer(
      (viewRange, {required onlyMinimapDecorations}) {
        reads.add(['$viewRange', onlyMinimapDecorations]);
        return decorations;
      },
      model,
      view,
    );
    return [
      for (final step
          in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
        () {
          if (step['reset']! as bool) {
            computer.reset();
          }
          decorations = [
            for (final decoration in step['decorations']! as List<Object?>)
              _toDecoration(model, decoration! as Map<String, Object?>),
          ];
          reads.clear();
          final a = 1 + (step['from']! as int) % view.lineCount;
          final b = 1 + (step['to']! as int) % view.lineCount;
          final from = math.min(a, b);
          final to = math.max(a, b);
          final result = computer.getDecorations(
            Range(from, 1, to, view.getLineMaxColumn(to)),
            onlyMinimapDecorations: step['minimap']! as bool,
          );
          return [
            for (final decoration in decorations)
              [
                decoration.isVisibleIn(model),
                decoration.isInComment(model),
                decoration.isInString(model),
              ],
            _describe(result),
            for (var line = from; line <= to; line++)
              _describeLine(
                view.getLineContent(line),
                LineDecoration.filter(
                  result.inlineDecorations[line - from],
                  lineNumber: line,
                  minLineColumn: view.getLineMinColumn(line),
                  maxLineColumn: view.getLineMaxColumn(line),
                ),
              ),
            [
              for (final line in computer.getInlineDecorations(
                1 + (step['from']! as int) % model.lineCount,
              ))
                line.map(_describeInline).toList(),
            ],
            [...reads],
          ];
        }(),
    ];
  }

  static ModelDecoration _toDecoration(
    TextModel model,
    Map<String, Object?> decoration,
  ) {
    Position position(String name) {
      final number = decoration[name]! as int;
      final line = 1 + number % model.lineCount;
      return Position(line, 1 + number ~/ 1000 % model.getLineMaxColumn(line));
    }

    final flags = decoration['flags']! as int;
    return ModelDecoration(
      id: '${decoration['id']}',
      ownerId: 0,
      range: Range.fromPositions(position('from'), position('to')),
      options: ModelDecorationOptions(
        description: '',
        inlineClassName: decoration['inline'] as String?,
        beforeContentClassName: decoration['before'] as String?,
        afterContentClassName: decoration['after'] as String?,
        inlineClassNameAffectsLetterSpacing: flags & 1 != 0,
        fontFamily: flags & 2 != 0 ? 'serif' : null,
        isWholeLine: flags & 4 != 0,
        hideInCommentTokens: flags & 8 != 0,
        hideInStringTokens: flags & 16 != 0,
      ),
    );
  }

  static Object? _describe(ViewDecorationsCollection result) => [
    [
      for (final ViewModelDecoration(:range, :options) in result.decorations)
        ['$range', options.inlineClassName, options.isWholeLine],
    ],
    [
      for (final line in result.inlineDecorations)
        line.map(_describeInline).toList(),
    ],
    result.hasVariableFonts,
  ];

  static Object? _describeInline(InlineDecoration decoration) => [
    '${decoration.range}',
    decoration.inlineClassName,
    decoration.type.index,
  ];

  static Object? _describeLineDecoration(LineDecoration decoration) => [
    decoration.startColumn,
    decoration.endColumn,
    decoration.className,
    decoration.type.index,
  ];

  static Object? _describeLine(String text, List<LineDecoration> decorations) =>
      [
        decorations.map(_describeLineDecoration).toList(),
        for (final segment in normalizeLineDecorations(
          text,
          [...decorations]..sort(),
        ))
          [
            segment.startOffset,
            segment.endOffset,
            segment.className,
            segment.metadata.value,
          ],
      ];

  /// The decorations of one line that come from a list, so that more of them
  /// meet than in the steps.
  static Object? _runLineDecorations(String text, Map<String, Object?> input) {
    final decorations = [
      for (final decoration
          in (input['lineDecorations']! as List<Object?>).cast<List<Object?>>())
        LineDecoration(
          decoration[0]! as int,
          (decoration[0]! as int) + (decoration[1]! as int),
          decoration[2]! as String,
          InlineDecorationType.values[decoration[3]! as int],
        ),
    ];
    final [a, b] = (input['cut']! as List<Object?>).cast<int>();
    final cut = LineDecoration.extractWrapped(
      decorations,
      math.min(a, b),
      math.max(a, b),
    );
    return [
      _describeLine(text, decorations),
      _describeLine(text, cut),
      ([...decorations]..sort()).map(_describeLineDecoration).toList(),
      for (final (index, decoration) in decorations.indexed)
        if (index > 0) decoration == decorations[index - 1],
    ];
  }
}

/// A view where the answer for a single position also depends on the affinity,
/// and on whether a place below hidden lines was asked for.
///
/// Only decorations of whole lines ask for single positions. Theirs are the ends
/// of a line, where nothing else shows the difference.
class _View extends WrappedView {
  new(super._model, super.width, super._indent);

  @override
  Position convertModelPositionToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
    bool allowZeroLineNumber = false,
    bool belowHiddenRanges = false,
  }) {
    final Position(:lineNumber, :column) = super
        .convertModelPositionToViewPosition(modelPosition, affinity: affinity);
    return Position(
      lineNumber,
      column + (belowHiddenRanges ? 1 : 0) + (affinity == .right ? 1 : 0),
    );
  }

  @override
  Range convertModelRangeToViewRange(
    Range modelRange, {
    PositionAffinity? affinity,
  }) => Range.fromPositions(
    super.convertModelPositionToViewPosition(
      modelRange.startPosition,
      affinity: affinity,
    ),
    super.convertModelPositionToViewPosition(
      modelRange.endPosition,
      affinity: affinity ?? .left,
    ),
  );
}

/// Knows comments between number signs and strings between quotes.
class const CommentTokenizer() implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => kNullState;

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
    final tokens = [0, 0];
    var type = StandardTokenType.other;
    for (var i = 0; i < line.length; i++) {
      final toggled = switch (line[i]) {
        '#' => StandardTokenType.comment,
        '"' => StandardTokenType.string,
        _ => null,
      };
      if (toggled != null) {
        type = type == toggled ? .other : toggled;
        tokens.addAll([i, type.index << kTokenTypeOffset]);
      }
    }
    return EncodedTokenizationResult(.fromList(tokens), const [], state);
  }
}
