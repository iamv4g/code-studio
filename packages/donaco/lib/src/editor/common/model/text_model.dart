import '../model.dart';

/// How a decoration looks and behaves.
///
/// Only what the interval tree needs. The rest comes with the text model, and
/// then also that an empty class name counts as none, that class names are
/// cleaned, and that the font options decide [affectsFont].
class const ModelDecorationOptions({
  final TrackedRangeStickiness stickiness = .alwaysGrowsWhenTypingAtEdges,
  final String? className,
  final String? glyphMarginClassName,

  /// Whether a replacement of the whole range, or more, collapses it.
  final bool collapseOnReplaceEdit = false,

  /// Whether the decoration changes the font.
  final bool affectsFont = false,
});
