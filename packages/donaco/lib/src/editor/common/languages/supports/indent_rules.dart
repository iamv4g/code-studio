import '../language_configuration.dart';

/// What the indentation rules of a language say about a line, combined with `|`.
extension type const IndentMetadata(int value) {
  static const none = IndentMetadata(0);
  static const increase = IndentMetadata(1);
  static const decrease = IndentMetadata(2);
  static const indentNextLine = IndentMetadata(4);
  static const unindent = IndentMetadata(8);

  IndentMetadata operator |(IndentMetadata other) =>
      IndentMetadata(value | other.value);

  /// Whether this has at least one of the flags of [other].
  bool contains(IndentMetadata other) => value & other.value != 0;
}

/// Answers what the indentation rules of a language say about a line.
class const IndentRulesSupport(final IndentationRule _indentationRules) {
  bool shouldIncrease(String text) =>
      _indentationRules.increaseIndentPattern.hasMatch(text);

  bool shouldDecrease(String text) =>
      _indentationRules.decreaseIndentPattern.hasMatch(text);

  bool shouldIndentNextLine(String text) =>
      _indentationRules.indentNextLinePattern?.hasMatch(text) ?? false;

  /// Whether the text matches `unIndentedLinePattern`.
  bool shouldIgnore(String text) =>
      _indentationRules.unIndentedLinePattern?.hasMatch(text) ?? false;

  IndentMetadata getIndentMetadata(String text) => [
    if (shouldIncrease(text)) IndentMetadata.increase,
    if (shouldDecrease(text)) IndentMetadata.decrease,
    if (shouldIndentNextLine(text)) IndentMetadata.indentNextLine,
    if (shouldIgnore(text)) IndentMetadata.unindent,
  ].fold(.none, (metadata, flag) => metadata | flag);
}
