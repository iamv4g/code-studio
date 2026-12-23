import 'core/range.dart';
import 'encoded_token_attributes.dart';
import 'model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'tokens/line_tokens.dart';
import 'tokens/sparse_multiline_tokens.dart';

/// Provides tokenization related functionality of the text model.
abstract interface class ITokenizationTextModelPart
    implements ILineTokensSource {
  bool get hasTokens;

  /// Replaces all semantic tokens with the provided [tokens].
  void setSemanticTokens(
    List<SparseMultilineTokens>? tokens, {
    required bool isComplete,
  });

  /// Merges the provided semantic tokens into existing semantic tokens.
  void setPartialSemanticTokens(
    Range range,
    List<SparseMultilineTokens>? tokens,
  );

  bool get hasCompleteSemanticTokens;

  bool get hasSomeSemanticTokens;

  /// Flush all tokenization state.
  void resetTokenization();

  /// Force tokenization information for [lineNumber] to be accurate.
  void forceTokenization(int lineNumber);

  /// If it is cheap, force tokenization information for [lineNumber] to be
  /// accurate.
  /// This is based on a heuristic.
  void tokenizeIfCheap(int lineNumber);

  /// Check if tokenization information is accurate for [lineNumber].
  bool hasAccurateTokensForLine(int lineNumber);

  /// Check if calling [forceTokenization] for this [lineNumber] will be cheap
  /// (time-wise).
  /// This is based on a heuristic.
  bool isCheapToTokenize(int lineNumber);

  /// Get the tokens for the line [lineNumber].
  /// The tokens might be inaccurate. Use [forceTokenization] to ensure accurate
  /// tokens.
  @override
  LineTokens getLineTokens(int lineNumber);

  /// Returns the standard token type for a character if the character were to be
  /// inserted at the given position.
  StandardTokenType getTokenTypeIfInsertingCharacter(
    int lineNumber,
    int column,
    String character,
  );

  /// Tokens the lines as if they were inserted at [lineNumber, lineNumber).
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines);

  String get languageId;

  String getLanguageIdAtPosition(int lineNumber, int column);

  void setLanguageId(String languageId, [String? source]);

  BackgroundTokenizationState get backgroundTokenizationState;
}

enum BackgroundTokenizationState { inProgress, completed }
