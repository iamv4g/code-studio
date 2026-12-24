import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import '../../core/test_language_id_codec.dart';
import '../../test_tokenization_support.dart';

typedef DocumentToken = ({
  String text,
  String languageId,
  StandardTokenType tokenType,
  bool hasBalancedBrackets,
});

/// A text with its tokens.
///
/// Upstream's `TokenizedDocument` of `tokenizer.test.ts`. It can take the place
/// of a text model itself, for the tests that need no other part of one.
class TokenizedDocument(List<DocumentToken> tokens)
    implements ITokenizerSource, ILineTokensSource {
  this {
    for (final token in tokens) {
      for (final (i, text) in token.text.split('\n').indexed) {
        if (i > 0) {
          _tokensByLine.add([]);
        }
        if (text.isNotEmpty) {
          _tokensByLine.last.add((
            text: text,
            metadata: TokenMetadata(
              _codec.encodeLanguageId(token.languageId).value |
                  token.tokenType.index << kTokenTypeOffset |
                  (token.hasBalancedBrackets ? kBalancedBracketsMask : 0),
            ),
          ));
        }
      }
    }
  }

  /// Knows the languages of the tokens.
  ILanguageIdCodec get codec => _codec;
  final _codec = TestLanguageIdCodec();
  final List<List<({String text, TokenMetadata metadata})>> _tokensByLine = [
    [],
  ];
  late final List<LineTokens> _lines = [
    for (final tokens in _tokensByLine)
      LineTokens.fromTextAndMetadata(tokens, _codec),
  ];

  @override
  int get lineCount => _lines.length;

  @override
  int getLineLength(int lineNumber) => _lines[lineNumber - 1].textLength;

  @override
  ILineTokensSource get tokenization => this;

  @override
  LineTokens getLineTokens(int lineNumber) => _lines[lineNumber - 1];

  String get text => [for (final line in _lines) line.lineContent].join('\n');

  /// Gives a text model with [text] these tokens.
  ITokenizationSupport get tokenizationSupport =>
      TestTokenizationSupport(initialState: const _LineState(0), (_, state) {
        final lineNumber = (state as _LineState).lineNumber;
        var offset = 0;
        return (
          tokens: [
            for (final (:text, :metadata) in _tokensByLine[lineNumber]) ...[
              (offset += text.length) - text.length,
              metadata.value,
            ],
          ],
          endState: _LineState(lineNumber + 1),
        );
      });

  String getTextBetween(Length start, Length end) => [
    for (var i = start.lineCount; i <= end.lineCount; i++)
      _lines[i].lineContent.substring(
        i == start.lineCount ? start.columnCount : 0,
        i == end.lineCount ? end.columnCount : null,
      ),
  ].join('\n');
}

class const _LineState(final int lineNumber) implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) =>
      other is _LineState && other.lineNumber == lineNumber;
}
