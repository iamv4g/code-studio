// Upstream: upstream_packages/vscode-textmate/src/tests/grammar.test.ts
import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:dextmate/src/grammar/grammar.dart';
import 'package:dextmate/src/grammar/scope_attributes.dart';
import 'package:dextmate/src/grammar/token_encoder.dart';
import 'package:dextmate/src/raw_grammar.dart';
import 'package:dextmate/src/theme.dart';
import 'package:test/test.dart';

import '../grammar_repository.dart';

void _expectAttributes(
  EncodedTokenAttributes actual,
  int languageId,
  StandardTokenType tokenType,
  bool containsBalancedBrackets,
  FontStyle fontStyle,
  int foreground,
  int background,
) {
  expect(
    {
      'languageId': actual.languageId,
      'tokenType': actual.tokenType,
      'containsBalancedBrackets': actual.containsBalancedBrackets,
      'fontStyle': actual.fontStyle,
      'foreground': actual.foreground,
      'background': actual.background,
    },
    {
      'languageId': languageId,
      'tokenType': tokenType,
      'containsBalancedBrackets': containsBalancedBrackets,
      'fontStyle': fontStyle,
      'foreground': foreground,
      'background': background,
    },
    reason: 'equals for ${actual.toRadixString(2).padLeft(32, '0')}',
  );
}

/// All values as upstream gives them, where 0 and null leave one as it is.
EncodedTokenAttributes _set(
  EncodedTokenAttributes attributes,
  int languageId,
  StandardTokenType? tokenType,
  bool? containsBalancedBrackets,
  FontStyle fontStyle,
  int foreground,
  int background,
) => attributes.copyWith(
  languageId: languageId,
  tokenType: tokenType,
  containsBalancedBrackets: containsBalancedBrackets,
  fontStyle: fontStyle,
  foreground: foreground,
  background: background,
);

const _kNone = EncodedTokenAttributes(0);

void main() {
  test('StackElementMetadata works', () {
    final value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
  });

  test('StackElementMetadata can overwrite languageId', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 2, null, false, .notSet, 0, 0);
    _expectAttributes(
      value,
      2,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
  });

  test('StackElementMetadata can overwrite tokenType', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, .comment, false, .notSet, 0, 0);
    _expectAttributes(
      value,
      1,
      .comment,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
  });

  test('StackElementMetadata can overwrite font style', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, null, false, .none, 0, 0);
    _expectAttributes(value, 1, .regEx, false, .none, 101, 102);
  });

  test('StackElementMetadata can overwrite font style with strikethrough', () {
    var value = _set(_kNone, 1, .regEx, false, .strikethrough, 101, 102);
    _expectAttributes(value, 1, .regEx, false, .strikethrough, 101, 102);

    value = _set(value, 0, null, false, .none, 0, 0);
    _expectAttributes(value, 1, .regEx, false, .none, 101, 102);
  });

  test('StackElementMetadata can overwrite foreground', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, null, false, .notSet, 5, 0);
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      5,
      102,
    );
  });

  test('StackElementMetadata can overwrite background', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, null, false, .notSet, 0, 7);
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      7,
    );
  });

  test('StackElementMetadata can overwrite balanced backet bit', () {
    var value = _set(
      _kNone,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, null, true, .notSet, 0, 0);
    _expectAttributes(
      value,
      1,
      .regEx,
      true,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );

    value = _set(value, 0, null, false, .notSet, 0, 0);
    _expectAttributes(
      value,
      1,
      .regEx,
      false,
      FontStyle.underline | FontStyle.bold,
      101,
      102,
    );
  });

  test('StackElementMetadata can work at max values', () {
    const maxLangId = 255;
    const maxTokenType = StandardTokenType.regEx;
    final maxFontStyle =
        FontStyle.bold | FontStyle.italic | FontStyle.underline;
    const maxForeground = 511;
    const maxBackground = 254;

    final value = _set(
      _kNone,
      maxLangId,
      maxTokenType,
      true,
      maxFontStyle,
      maxForeground,
      maxBackground,
    );
    _expectAttributes(
      value,
      maxLangId,
      maxTokenType,
      true,
      maxFontStyle,
      maxForeground,
      maxBackground,
    );
  });

  // Upstream skips "Shadowed rules are resolved correctly" here, see "Which rule a
  // name means" in port/notes/coloring.md.

  List<FontRange> fontsOf(
    String line, {
    required Map<String, Object?> setting,
    required Map<String, Object?> grammar,
  }) {
    final raw = RawGrammar(grammar);
    final encoder = TokenEncoder(
      TokenTheme.parse(
        RawTheme({
          'settings': [setting],
        }),
      ),
      const GrammarConfiguration(),
    );
    final result = Grammar(
      raw,
      GrammarRepository([raw]),
    ).tokenizeLine(line, null);
    return encoder.encode(result).fonts;
  }

  test('Fonts are correctly set', () {
    final fonts = fontsOf(
      'bar hello',
      setting: {
        'scope': 'bar.test',
        'settings': {
          'fontFamily': 'monospace',
          'fontSize': 1.2,
          'lineHeight': 3,
        },
      },
      grammar: {
        'scopeName': 'source.test',
        'patterns': [
          {'match': r'\bbar\b', 'name': 'bar.test'},
        ],
      },
    );
    expect(fonts, [
      (start: 0, end: 3, font: const FontAttributes('monospace', 1.2, 3)),
    ]);
  });

  test('Fonts are correctly set 2', () {
    final fonts = fontsOf(
      'function g() {}',
      setting: {
        'scope': 'entity.name.function.ts',
        'settings': {
          'fontFamily': 'Times New Roman',
          'fontSize': 1.3,
          'lineHeight': 3,
        },
      },
      grammar: {
        'scopeName': 'source.ts',
        'patterns': [
          {'match': 'g', 'name': 'entity.name.function.ts'},
        ],
      },
    );
    expect(fonts, [
      (
        start: 9,
        end: 10,
        font: const FontAttributes('Times New Roman', 1.3, 3),
      ),
    ]);
  });
}
