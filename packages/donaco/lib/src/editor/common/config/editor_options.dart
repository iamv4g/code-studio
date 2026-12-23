/// Configuration options for auto indentation in the editor.
enum EditorAutoIndentStrategy {
  none,
  keep,
  brackets,
  advanced,
  full;

  /// Whether this does at least what [other] does.
  bool operator >=(EditorAutoIndentStrategy other) => index >= other.index;
}
