import 'dart:math' as math;
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokenization_text_model_part.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/tokens/token_with_text_array.dart';

import '../scenario.dart';

/// Covers `encodedTokenAttributes.ts`, `lineTokens.ts` and
/// `tokenWithTextArray.ts`.
class LineTokensScenario extends Scenario {
  const LineTokensScenario();

  static final _colorMap = [for (var i = 0; i < 512; i++) '#$i'];

  @override
  String get name => 'lineTokens';

  @override
  Object? generate(Rng rng) {
    int metadata() => rng.below(1 << 16) * (1 << 16) + rng.below(1 << 16);
    String text(int length) =>
        String.fromCharCodes([for (; length > 0; length--) 97 + rng.below(26)]);
    final lengths = [
      for (var i = rng.below(6); i > 0; i--) rng.below(5) + rng.below(2),
    ];
    final tokens = <int>[];
    var length = 0;
    for (final tokenLength in lengths) {
      tokens.addAll([length += tokenLength, metadata()]);
    }
    // Some tokens are older than their text.
    final misfit = rng.below(10) == 0 ? rng.below(5) - 2 : 0;
    List<int> slice() {
      final start = rng.below(length + 1);
      final end = start + rng.below(length + 3 - start);
      return [start, end, rng.below(3)];
    }

    var offset = 0;
    return {
      'text': text(length + misfit < 0 ? 0 : length + misfit),
      'tokens': tokens,
      'other': switch (rng.below(6)) {
        0 || 1 => tokens,
        2 => tokens.take(math.max(0, tokens.length - 2)).toList(),
        _ => [
          for (final value in tokens) rng.below(8) == 0 ? value + 1 : value,
          if (rng.below(5) == 0) ...[length + 1, 0],
        ],
      },
      'inserted': [
        for (var i = rng.below(4); i > 0; i--)
          [offset += rng.below(4), text(rng.below(3)), metadata()],
      ],
      'slice': slice(),
      'otherSlice': slice(),
      'startOffsets': [
        for (var i = rng.below(5); i > 0; i--) ...[rng.below(9), rng.below(9)],
      ],
    };
  }

  static List<Object?> _describe(IViewLineTokens tokens) {
    final result = <Object?>[tokens.count, tokens.lineContent];
    tokens.forEach((i) {
      final presentation = tokens.getPresentation(i);
      result.add([
        tokens.getEndOffset(i),
        tokens.getTokenText(i),
        tokens.getMetadata(i),
        tokens.getLanguageId(i),
        tokens.getStandardTokenType(i).index,
        tokens.getForeground(i),
        tokens.getClassName(i),
        tokens.getInlineStyle(i, _colorMap),
        presentation.foreground,
        presentation.italic,
        presentation.bold,
        presentation.underline,
        presentation.strikethrough,
      ]);
    });
    return result;
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    const codec = _Codec();
    var errors = 0;
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => errors++;
    try {
      final text = input['text']! as String;
      final line = LineTokens(.fromList(numbers('tokens')), text, codec);
      final other = LineTokens(.fromList(numbers('other')), text, codec);
      final [start, end, delta] = numbers('slice');
      final [otherStart, otherEnd, otherDelta] = numbers('otherSlice');
      final slice = line.sliceAndInflate(start, end, delta);
      final range = OffsetRange(start, end);
      final array = TokenArray.fromLineTokens(line);
      final withText = TokenWithTextArray.fromLineTokens(line);
      final model = _Model(line);
      final converted = Uint32List.fromList(numbers('startOffsets'));
      LineTokens.convertToEndOffset(converted, text.length);
      final first = line.getMetadata(0);
      return [
        _describe(line),
        line.toString(),
        line.textLength,
        _describe(line.inflate()),
        _describe(slice),
        _describe(line.sliceZeroCopy(range)),
        _describe(LineTokens.empty(text, codec)),
        _describe(
          line.withInserted([
            for (final inserted in input['inserted']! as List<Object?>)
              if (inserted! as List<Object?> case [
                final int offset,
                final String text,
                final int metadata,
              ])
                (
                  offset: offset,
                  text: text,
                  tokenMetadata: TokenMetadata(metadata),
                ),
          ]),
        ),
        [
          for (var i = 0; i < text.length + 3; i++)
            [
              line.findTokenIndexAtOffset(i),
              slice.findTokenIndexAtOffset(i),
              getStandardTokenTypeAtPosition(model, Position(1, i + 1))?.index,
            ],
        ],
        getStandardTokenTypeAtPosition(model, const Position(2, 1))?.index,
        [
          line.equals(other),
          line.equals(slice),
          slice.equals(line),
          slice.equals(other.sliceAndInflate(otherStart, otherEnd, otherDelta)),
          slice.equals(line.sliceAndInflate(otherStart, otherEnd, otherDelta)),
          slice.equals(other.sliceAndInflate(start, end, delta)),
        ],
        _describe(line.getTokensInRange(range).toLineTokens(text, codec)),
        _describe(
          array.slice(range).append(array).toLineTokens(text + text, codec),
        ),
        array.map(
          (range, info) => [
            range.start,
            range.endExclusive,
            info.length,
            info.metadata,
          ],
        ),
        _describe(withText.slice(range).append(withText).toLineTokens(codec)),
        withText.map(
          (range, info) => [
            range.start,
            range.endExclusive,
            info.text,
            info.metadata,
          ],
        ),
        converted,
        [
          first.languageId,
          first.containsBalancedBrackets,
          first.background,
          first.fontStyle,
        ],
        errors,
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

class _Model(LineTokens tokens) implements ITextModel {
  @override
  final ITokenizationTextModelPart tokenization = _Tokenization(tokens);

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Tokenization(final LineTokens _tokens)
    implements ITokenizationTextModelPart {
  @override
  bool isCheapToTokenize(int lineNumber) => lineNumber == 1;

  @override
  void forceTokenization(int lineNumber) {}

  @override
  LineTokens getLineTokens(int lineNumber) => _tokens;

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
