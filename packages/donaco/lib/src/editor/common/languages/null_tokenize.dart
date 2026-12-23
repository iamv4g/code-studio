import 'dart:typed_data';

import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../tokens/line_tokens.dart';

/// The state of a tokenizer that has none.
const IState kNullState = _NullState();

class const _NullState() implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) => identical(this, other);
}

TokenizationResult nullTokenize(String languageId, IState state) =>
    TokenizationResult([Token(0, '', languageId)], state);

EncodedTokenizationResult nullTokenizeEncoded(
  LanguageId languageId,
  IState? state,
) => EncodedTokenizationResult(
  Uint32List(2)..[1] = LineTokens.defaultTokenMetadata.value | languageId.value,
  const [],
  state ?? kNullState,
);
