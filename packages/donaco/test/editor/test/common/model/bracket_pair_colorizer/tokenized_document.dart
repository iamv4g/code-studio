import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import '../../core/test_language_id_codec.dart';

typedef DocumentToken = ({
  String text,
  String languageId,
  StandardTokenType tokenType,
  bool hasBalancedBrackets,
});

/// A text with its tokens.
///
/// Upstream's `TokenizedDocument` of `tokenizer.test.ts`, which also makes a
/// tokenizer for a text model from them.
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

  String getTextBetween(Length start, Length end) => [
    for (var i = start.lineCount; i <= end.lineCount; i++)
      _lines[i].lineContent.substring(
        i == start.lineCount ? start.columnCount : 0,
        i == end.lineCount ? end.columnCount : null,
      ),
  ].join('\n');
}
