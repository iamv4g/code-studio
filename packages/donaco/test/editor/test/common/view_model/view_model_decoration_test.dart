import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model/view_model_decoration.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';
import '../test_tokenization_support.dart';

/// Makes a token of each character: `c` is a comment and `s` a string.
final _support = TestTokenizationSupport(
  (line, state) => (
    tokens: [
      for (var i = 0; i < line.length; i++) ...[
        i,
        switch (line[i]) {
              'c' => StandardTokenType.comment,
              's' => StandardTokenType.string,
              _ => StandardTokenType.other,
            }.index <<
            kTokenTypeOffset,
      ],
    ],
    endState: state,
  ),
);

void main() {
  late TextModel model;
  setUp(() {
    addTearDown(tokenizationRegistry.register('test', _support).dispose);
    model = createTextModel('acca\ncc\n\nccs\nss', languageId: 'test');
    addTearDown(model.dispose);
    model.tokenization.forceTokenization(5);
  });

  ModelDecoration decoration(
    Range range, {
    bool hideInCommentTokens = false,
    bool hideInStringTokens = false,
  }) => ModelDecoration(
    id: '',
    ownerId: 0,
    range: range,
    options: ModelDecorationOptions(
      description: 'test',
      hideInCommentTokens: hideInCommentTokens,
      hideInStringTokens: hideInStringTokens,
    ),
  );

  test('a decoration is in a comment if all tokens that it touches are', () {
    bool isInComment(int startLine, int startColumn, int endLine, int end) =>
        decoration(Range(startLine, startColumn, endLine, end))
            .isInComment(model);

    expect(isInComment(1, 2, 1, 3), isTrue);
    // The token at the end counts, also if the range ends before it.
    expect(isInComment(1, 2, 1, 4), isFalse);
    expect(isInComment(1, 1, 1, 3), isFalse);
    expect(isInComment(2, 1, 2, 3), isTrue);
    expect(isInComment(4, 1, 4, 2), isTrue);
    expect(isInComment(4, 1, 4, 3), isFalse);
    // An empty line has one token, which is no comment.
    expect(isInComment(2, 1, 4, 2), isFalse);
    expect(isInComment(1, 2, 2, 1), isFalse);
    expect(isInComment(5, 1, 5, 2), isFalse);
  });

  test('a decoration is in a string if all tokens that it touches are', () {
    expect(decoration(const Range(5, 1, 5, 3)).isInString(model), isTrue);
    expect(decoration(const Range(4, 3, 5, 3)).isInString(model), isTrue);
    expect(decoration(const Range(4, 2, 5, 3)).isInString(model), isFalse);
  });

  test('the options say in which tokens a decoration is hidden', () {
    List<bool> visible(Range range) => [
      for (final (comment, string) in [
        (false, false),
        (true, false),
        (false, true),
        (true, true),
      ])
        decoration(
          range,
          hideInCommentTokens: comment,
          hideInStringTokens: string,
        ).isVisibleIn(model),
    ];

    expect(visible(const Range(2, 1, 2, 2)), [true, false, true, false]);
    expect(visible(const Range(5, 1, 5, 2)), [true, true, false, false]);
    expect(visible(const Range(1, 1, 1, 2)), [true, true, true, true]);
  });
}
