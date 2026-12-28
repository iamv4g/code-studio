import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/languages/text_to_html_tokenizer.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `textToHtmlTokenizer.ts`, and `getRichTextToCopy` of
/// `viewModelImpl.ts`.
///
/// The name of the default font is `D` in the inputs and the results, as it
/// depends on the system.
class TextToHtmlScenario extends Scenario {
  const TextToHtmlScenario();

  static const _texts = [
    ...['a', 'b', 'bc', ' ', ' ', '  ', '\t', '\t', '<', '>', '&', '"', '😀'],
    ...['漢', 'ế', '\u0000', '\ufeff', '\u2028', '\u2029', '\u0085', '\ud83d'],
    ...['\n', '\n', '\n', '\n\n', '\r', '\r1', '\r\n'],
  ];

  static const _fonts = [
    ...['D', 'Menlo', 'Fira Code', 'A+B', '"Fira Code"', "'A B', C", 'A,B'],
    ...['A:B', 'A;B', r'A\B', 'A/B', 'A<B', 'A>B', 'A"B', '', '漢 字'],
  ];

  @override
  String get name => 'textToHtml';

  @override
  Object? generate(Rng rng) => {
    'text': [
      for (var i = rng.below(20); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join(),
    'language': rng.below(8) == 0 ? 'plaintext' : 'a',
    'hasTokens': rng.below(8) > 0,
    // The metadata of the tokens, one after the other
    'metadata': [
      for (var i = 1 + rng.below(4); i > 0; i--)
        rng.below(12) << kForegroundOffset | rng.below(16) << kFontStyleOffset,
    ],
    'colors': [
      for (var i = rng.below(14); i > 0; i--)
        [rng.below(256), rng.below(256), rng.below(256), rng.below(3) / 2],
    ],
    'font': {
      'family': _fonts[rng.below(_fonts.length)],
      'weight': const ['normal', 'bold', '350'][rng.below(3)],
      'size': const [12, 14, 13.5, 9.1][rng.below(4)],
      'lineHeight': 8 + rng.below(30),
    },
    'tabSize': 1 + rng.below(8),
    'ranges': [
      for (var i = rng.below(5) == 0 ? rng.below(3) : 1; i > 0; i--)
        rng.below(3) == 0
            ? [for (var i = 0, n = rng.below(20); i < 2; i++) n]
            : [rng.below(20), rng.below(20)],
    ],
    'emptySelectionClipboard': rng.below(3) > 0,
    'useNbsp': rng.below(2) == 0,
    'offsets': [rng.below(8), rng.below(24)]..sort(),
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<Object?> list(String key) => input[key]! as List<Object?>;
    final text = input['text']! as String;
    final tabSize = input['tabSize']! as int;
    final [start, end] = list('offsets').cast<int>();
    final support = _Support(list('metadata').cast());
    final colors = [
      for (final color in list('colors'))
        if (color! as List<Object?> case [
          final int r,
          final int g,
          final int b,
          final num a,
        ])
          EditorColor(Rgba(r, g, b, a.toDouble())),
    ];
    final registration = input['hasTokens']! as bool
        ? tokenizationRegistry.register('a', support)
        : null;
    tokenizationRegistry.setColorMap(colors);
    final model = createModel(
      text,
      Configurations(const LanguageConfiguration()),
      tabSize: tabSize,
      languages: [input['language']! as String],
    );
    final font = input['font']! as Map<String, Object?>;
    final viewModel = createViewContext(
      model,
      const {},
      Configurations(const LanguageConfiguration()),
      fontInfo: createFontInfo(
        font['lineHeight']! as int,
        family: (font['family']! as String).replaceAll('D', defaultFontFamily),
        weight: font['weight']! as String,
        size: (font['size']! as num).toDouble(),
      ),
    ).viewModel;
    try {
      model.tokenization.forceTokenization(model.lineCount);
      final copied = viewModel.getRichTextToCopy([
        for (final range in list('ranges'))
          if (range! as List<Object?> case [final int from, final int to])
            Range.fromPositions(
              model.getPositionAt(from < to ? from : to),
              model.getPositionAt(from < to ? to : from),
            ),
      ], emptySelectionClipboard: input['emptySelectionClipboard']! as bool);
      final codec = _Codec();
      final line = text.replaceAll('\n', '');
      final tokens = support
          .tokenizeEncoded(line, kNullState, hasEol: true)
          .tokens;
      LineTokens.convertToEndOffset(tokens, line.length);
      final html = StringBuffer();
      ColoredLineWriter(
        html,
        colorMap: [for (final color in colors) color.formatHex()],
        tabSize: tabSize,
        useNbsp: input['useNbsp']! as bool,
      ).write(
        line,
        LineTokens(tokens, line, codec),
        startOffset: start,
        endOffset: end,
      );
      return [
        copied?.mode,
        copied?.toHtml().replaceAll(defaultFontFamily, 'D'),
        '$html',
        tokenizeWith(registration == null ? null : support, text, codec),
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
      registration?.dispose();
      tokenizationRegistry.setColorMap(const []);
    }
  }
}

class _Codec implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) => .plainText;

  @override
  String decodeLanguageId(LanguageId languageId) => 'a';
}

/// A token ends where a sign follows one of another kind. They have the
/// [_metadata] in turn.
class _Support(final List<int> _metadata) implements ITokenizationSupport {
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
  Never tokenize(String line, IState state, {required bool hasEol}) =>
      throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    final tokens = <int>[];
    for (var i = 0; i < line.length; i++) {
      if (i == 0 || line.codeUnitAt(i) % 3 != line.codeUnitAt(i - 1) % 3) {
        tokens.addAll([i, _metadata[tokens.length ~/ 2 % _metadata.length]]);
      }
    }
    return EncodedTokenizationResult(
      Uint32List.fromList(tokens),
      const [],
      state,
    );
  }
}
