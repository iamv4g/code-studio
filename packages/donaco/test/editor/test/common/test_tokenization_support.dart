import 'dart:typed_data';

import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/null_tokenize.dart';
import 'package:donaco/src/editor/common/model.dart';

/// A tokenizer made of one function, which returns the start and the metadata
/// of each token in turn.
class TestTokenizationSupport(
  final ({List<int> tokens, IState endState}) Function(
    String line,
    IState state,
  )
  _tokenize, {
  final IState _initialState = kNullState,
}) implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => _initialState;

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
    final (:tokens, :endState) = _tokenize(line, state);
    return EncodedTokenizationResult(
      Uint32List.fromList(tokens),
      const [],
      endState,
    );
  }
}
