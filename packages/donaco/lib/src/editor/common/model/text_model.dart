import 'dart:math' as math;

import '../../../base/common/html_content.dart';
import '../model.dart';

const _kLineHeightCeiling = 300.0;

/// Options for a model decoration.
///
/// It takes the place of upstream's `IModelDecorationOptions` too. An empty
/// name of a class counts as none, and characters that such a name cannot have
/// become spaces.
class ModelDecorationOptions({
  /// A debug description that can be used for inspecting model decorations.
  required final String description,

  /// Customize the growing behavior of the decoration when typing at the edges
  /// of the decoration.
  final TrackedRangeStickiness stickiness = .alwaysGrowsWhenTypingAtEdges,
  String? className,

  /// Indicates whether the decoration should span across the entire line when it
  /// continues onto the next line.
  final bool shouldFillLineOnLineBreak = false,
  String? blockClassName,

  /// Indicates if this block should be rendered after the last line.
  /// In this case, the range must be empty and set to the last line.
  final bool blockIsAfterEnd = false,
  final bool blockDoesNotCollapse = false,
  final ({double top, double right, double bottom, double left})? blockPadding,

  /// Messages to be rendered when hovering over the glyph margin decoration.
  final List<MarkdownString>? glyphMarginHoverMessage,

  /// Messages to render as the decoration message.
  final List<MarkdownString>? hoverMessage,

  /// Plain text to copy from the decoration hover instead of its rendered
  /// message.
  final String? hoverMessageCopyContent,

  /// Messages to render as the line number message.
  final List<MarkdownString>? lineNumberHoverMessage,

  /// Should the decoration expand to encompass a whole line.
  final bool isWholeLine = false,

  /// Always render the decoration (even when the range it encompasses is
  /// collapsed).
  final bool showIfCollapsed = false,

  /// Collapse the decoration if its entire range is being replaced via an edit.
  final bool collapseOnReplaceEdit = false,

  /// Specifies the stack order of a decoration.
  /// A decoration with greater stack order is always in front of a decoration
  /// with a lower stack order when the decorations are on the same line.
  final int zIndex = 0,

  /// If set, render this decoration in the overview ruler.
  final ModelDecorationOverviewRulerOptions? overviewRuler,

  /// If set, render this decoration in the minimap.
  final ModelDecorationMinimapOptions? minimap,
  String? glyphMarginClassName,
  ModelDecorationGlyphMarginOptions glyphMargin = const .new(),
  double? lineHeight,
  String? fontFamily,
  String? fontSize,
  String? fontWeight,
  String? fontStyle,
  bool affectsFont = false,
  String? linesDecorationsClassName,
  String? linesDecorationsTooltip,
  String? lineNumberClassName,
  String? firstLineDecorationClassName,
  String? marginClassName,
  String? inlineClassName,

  /// If there is an [inlineClassName] which affects letter spacing.
  final bool inlineClassNameAffectsLetterSpacing = false,
  String? beforeContentClassName,
  String? afterContentClassName,

  InjectedTextOptions? after,
  InjectedTextOptions? before,

  /// If set, this decoration will not be rendered for comment tokens.
  final bool hideInCommentTokens = false,

  /// If set, this decoration will not be rendered for string tokens.
  final bool hideInStringTokens = false,

  /// The text direction of the decoration.
  final EditorTextDirection? textDirection,
}) {
  /// CSS class name describing the decoration.
  final String? className = _cleanClassName(className);

  final String? blockClassName = _cleanClassName(blockClassName);

  /// If set, the decoration will be rendered in the glyph margin with this CSS
  /// class name.
  final String? glyphMarginClassName = _cleanClassName(glyphMarginClassName);

  /// Where in the glyph margin to render the decoration, or null without a
  /// [glyphMarginClassName].
  final ModelDecorationGlyphMarginOptions? glyphMargin =
      _isSet(glyphMarginClassName) ? glyphMargin : null;

  /// If set, the decoration will override the line height of the lines it
  /// spans. This value is a multiplier to the default line height, at most 300.
  final double? lineHeight = lineHeight == null || lineHeight == 0
      ? null
      : math.min(lineHeight, _kLineHeightCeiling);

  /// Font size
  final String? fontSize = _isSet(fontSize) ? fontSize : null;

  /// Whether the decoration affects the font.
  ///
  /// The options of a font imply it. Without them it has to be given if
  /// [inlineClassName] stands for another font.
  final bool affectsFont =
      affectsFont ||
      _isSet(fontSize) ||
      _isSet(fontFamily) ||
      _isSet(fontWeight) ||
      _isSet(fontStyle);

  /// If set, the decoration will be rendered in the lines decorations with this
  /// CSS class name.
  final String? linesDecorationsClassName = _cleanClassName(
    linesDecorationsClassName,
  );

  /// Controls the tooltip text of the line decoration.
  ///
  /// The text as it was given, which is not encoded for HTML: a view that
  /// writes HTML has to do it.
  final String? linesDecorationsTooltip = _isSet(linesDecorationsTooltip)
      ? linesDecorationsTooltip
      : null;

  /// If set, the decoration will be rendered on the line number.
  final String? lineNumberClassName = _cleanClassName(lineNumberClassName);

  /// If set, the decoration will be rendered in the lines decorations with this
  /// CSS class name, but only for the first line in case of line wrapping.
  final String? firstLineDecorationClassName = _cleanClassName(
    firstLineDecorationClassName,
  );

  /// If set, the decoration will be rendered in the margin (covering its full
  /// width) with this CSS class name.
  final String? marginClassName = _cleanClassName(marginClassName);

  /// If set, the decoration will be rendered inline with the text with this CSS
  /// class name.
  /// Please use this only for CSS rules that must impact the text. For example,
  /// use [className] to have a background color decoration.
  final String? inlineClassName = _cleanClassName(inlineClassName);

  /// If set, the decoration will be rendered before the text with this CSS class
  /// name.
  final String? beforeContentClassName = _cleanClassName(
    beforeContentClassName,
  );

  /// If set, the decoration will be rendered after the text with this CSS class
  /// name.
  final String? afterContentClassName = _cleanClassName(afterContentClassName);

  /// If set, text will be injected in the view after the range.
  final InjectedTextOptions? after = after?._cleaned;

  /// If set, text will be injected in the view before the range.
  final InjectedTextOptions? before = before?._cleaned;

  static final empty = ModelDecorationOptions(description: 'empty');
}

bool _isSet(String? text) => text != null && text.isNotEmpty;

final _invalidInClassName = RegExp('[^a-zA-Z0-9_-]');

String? _cleanClassName(String? className) =>
    _isSet(className) ? className!.replaceAll(_invalidInClassName, ' ') : null;

extension on InjectedTextOptions {
  /// With a class name as that of a decoration, and without a width that is
  /// not a length.
  InjectedTextOptions get _cleaned => InjectedTextOptions(
    content: content,
    tokens: tokens,
    inlineClassName: _cleanClassName(inlineClassName),
    inlineClassNameAffectsLetterSpacing: inlineClassNameAffectsLetterSpacing,
    widthInEm: switch (widthInEm) {
      final width? when width >= 0 && width.isFinite => width,
      _ => null,
    },
    attachedData: attachedData,
    cursorStops: cursorStops,
  );
}
