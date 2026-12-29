// Upstream: upstream_packages/vscode-textmate/src/tests/grammar.test.ts
import 'package:dextmate/src/encoded_token_attributes.dart';
import 'package:test/test.dart';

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
}
