import 'dart:typed_data';

import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/supports.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import 'core/test_language_id_codec.dart';

typedef TokenText = ({String text, StandardTokenType type});

ScopedLineTokens createFakeScopedLineTokens(List<TokenText> rawTokens) {
  final tokens = Uint32List(rawTokens.length << 1);
  final line = StringBuffer();

  for (final (i, (:text, :type)) in rawTokens.indexed) {
    tokens[i << 1] = line.length;
    tokens[(i << 1) + 1] = type.index << kTokenTypeOffset;
    line.write(text);
  }

  LineTokens.convertToEndOffset(tokens, line.length);
  return .atOffset(
    LineTokens(tokens, line.toString(), TestLanguageIdCodec()),
    0,
  );
}
