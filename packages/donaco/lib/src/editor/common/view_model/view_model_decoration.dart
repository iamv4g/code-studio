import '../core/range.dart';
import '../encoded_token_attributes.dart';
import '../model.dart';
import '../model/text_model.dart';

/// A decoration of the text with its place in the view.
class const ViewModelDecoration(
  final Range range,
  final ModelDecorationOptions options,
);

/// Whether the tokens under a decoration let it be seen.
extension ModelDecorationVisibility on ModelDecoration {
  bool isVisibleIn(ITextModel model) =>
      !(options.hideInCommentTokens && isInComment(model)) &&
      !(options.hideInStringTokens && isInString(model));

  /// Whether all tokens that it touches belong to comments.
  bool isInComment(ITextModel model) => _hasOnlyTokensOf(.comment, model);

  /// Whether all tokens that it touches belong to strings.
  bool isInString(ITextModel model) => _hasOnlyTokensOf(.string, model);

  bool _hasOnlyTokensOf(StandardTokenType type, ITextModel model) {
    for (
      var lineNumber = range.startLineNumber;
      lineNumber <= range.endLineNumber;
      lineNumber++
    ) {
      final tokens = model.tokenization.getLineTokens(lineNumber);
      final isEndLine = lineNumber == range.endLineNumber;
      for (
        var i = lineNumber == range.startLineNumber
            ? tokens.findTokenIndexAtOffset(range.startColumn - 1)
            : 0;
        i < tokens.count;
        i++
      ) {
        if (isEndLine && tokens.getStartOffset(i) > range.endColumn - 1) {
          break;
        }
        if (tokens.getStandardTokenType(i) != type) {
          return false;
        }
      }
    }
    return true;
  }
}
