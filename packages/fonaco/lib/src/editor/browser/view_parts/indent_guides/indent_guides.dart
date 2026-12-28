import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show listEquals, protected, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';

/// Where a guide is in its line, from the start of the text, and what gives it its
/// color. A guide without a [side] is a line from the top to the bottom at the left
/// side of its room, the others are lines along the top or the bottom.
typedef PlacedGuide = ({
  double left,
  double width,
  GuideSide? side,
  GuideColor color,
});

enum GuideSide { top, bottom }

typedef GuideColor = ({bool isOfBrackets, bool isActive, int level});

/// Paints the thin lines that show the indentation and the pairs of brackets,
/// behind the text.
class IndentGuidesOverlay(super.context) extends ViewOverlay {
  /// The guides of the lines in view that have some, from the left to the right.
  @visibleForTesting
  Map<int, List<PlacedGuide>> get guides => _guides;
  Map<int, List<PlacedGuide>> _guides = const {};

  /// Where the first cursor was when the guides were found.
  Position? _cursor;

  /// The guide around the cursor in [_guides], as long as there are none of brackets,
  /// which depend on the cursor too.
  ActiveIndentGuideInfo? _active;

  /// Of the text when the guides were found. No event tells of another one as long as
  /// the size of a tab stays.
  int? _indentSize;
  int get _modelIndentSize => context.viewModel.model.options.indentSize;

  /// Whether nothing but the cursor has changed since the guides were found.
  bool _onlyCursorMoved = false;

  EditorGuidesOptions get _options =>
      context.configuration.options.get(.guides);

  @override
  @protected
  bool concerns(ViewEvent event) {
    if (event is ViewThemeChangedEvent) {
      _colors.clear();
    }
    if (event is ViewCursorStateChangedEvent) {
      if (_indentSize != _modelIndentSize) {
        _onlyCursorMoved = false;
        return true;
      }
      final cursor = event.selections.first.position;
      final EditorGuidesOptions(:bracketPairs, :highlightActiveIndentation) =
          _options;
      return bracketPairs != .none
          ? cursor != _cursor
          : highlightActiveIndentation != .off &&
                cursor.lineNumber != _cursor?.lineNumber;
    }
    final isConcerned =
        event is! ViewFocusChangedEvent &&
        (super.concerns(event) ||
            // Comes for the pairs of brackets too, as their colors are decorations.
            event is ViewDecorationsChangedEvent ||
            event is ViewLanguageConfigurationEvent ||
            event is ViewLinesChangedEvent);
    _onlyCursorMoved = _onlyCursorMoved && !isConcerned;
    return isConcerned;
  }

  @override
  void forceShouldRender() {
    super.forceShouldRender();
    _onlyCursorMoved = false;
  }

  /// Without a guide there is nothing that could be seen at another place.
  @override
  bool get hasChanged => super.hasChanged && (_hadGuides || _guides.isNotEmpty);

  /// Whether it had a guide the last time that it was painted.
  bool _hadGuides = false;

  @override
  bool prepareLines(RenderingContext context) {
    final options = _options;
    final ViewportData(:startLineNumber, :endLineNumber, :selections) =
        context.viewport;
    final cursor = _cursor = selections.first.position;
    final viewModel = this.context.viewModel;
    final activeBefore = _active;
    final active = _active = viewModel.findActiveIndentGuide(
      startLineNumber,
      endLineNumber,
      cursor: cursor,
      options: options,
    );
    if (_onlyCursorMoved &&
        options.bracketPairs == .none &&
        _indentSize == _modelIndentSize) {
      if (active == activeBefore) {
        return false;
      }
      final hadOne = _highlight(activeBefore, isActive: false);
      return _highlight(active, isActive: true) || hadOne;
    }
    _indentSize = _modelIndentSize;
    final before = _guides;
    // Should this fail, nothing is left of what was there.
    _guides = const {};
    if (options.indentation || options.bracketPairs != .none) {
      final lines = viewModel.getGuides(
        startLineNumber,
        endLineNumber,
        cursor: cursor,
        options: options,
      );
      _guides = {
        for (final (i, guides) in lines.indexed)
          if (guides.isNotEmpty)
            startLineNumber + i: _place(context, startLineNumber + i, guides),
      };
    }
    _onlyCursorMoved = true;
    return before.length != _guides.length ||
        _guides.entries.any((it) => !listEquals(before[it.key], it.value));
  }

  /// Returns whether a line in view has the guide [active].
  bool _highlight(ActiveIndentGuideInfo? active, {required bool isActive}) {
    if (active == null || active.indent == 0) {
      return false;
    }
    // Without those of brackets a line has a guide for each level.
    final index = active.indent - 1;
    var hasGuide = false;
    // Not through the lines of the guide, which goes as far as the cursor.
    for (final MapEntry(key: line, value: guides) in _guides.entries) {
      if (active.startLineNumber <= line &&
          line <= active.endLineNumber &&
          index < guides.length) {
        final (:left, :width, :side, :color) = guides[index];
        guides[index] = (
          left: left,
          width: width,
          side: side,
          color: (
            isOfBrackets: color.isOfBrackets,
            isActive: isActive,
            level: color.level,
          ),
        );
        hasGuide = true;
      }
    }
    return hasGuide;
  }

  List<PlacedGuide> _place(
    RenderingContext context,
    int lineNumber,
    List<IndentGuide> guides,
  ) {
    final options = this.context.configuration.options;
    final FontInfo(:spaceWidth, :typicalHalfwidthCharacterWidth) = options.get(
      .fontInfo,
    );
    final EditorLayoutInfo(:wrappingColumn) = options.get(.layoutInfo);
    // Behind the place where the lines are wrapped there are none.
    final end = wrappingColumn > 0
        ? wrappingColumn * typicalHalfwidthCharacterWidth
        : double.infinity;
    double? leftOf(int column) => context
        .visibleRangeForPosition(Position(lineNumber, column))
        ?.left
        .toDouble();

    final start = leftOf(1) ?? 0;
    final result = <PlacedGuide>[];
    for (final IndentGuide(
          :column,
          :visibleColumn,
          :horizontalLine,
          :isOfBrackets,
          :isActive,
          :colorLevel,
        )
        in guides) {
      final left = column == null
          ? start + (visibleColumn! - 1) * spaceWidth
          : leftOf(column) ?? start;
      if (left > end) {
        break;
      }
      result.add((
        left: left,
        width: switch (horizontalLine) {
          null => spaceWidth,
          IndentGuideHorizontalLine(:final endColumn) =>
            (leftOf(endColumn) ?? left + spaceWidth) - left,
        },
        side: switch (horizontalLine?.top) {
          null => null,
          true => .top,
          false => .bottom,
        },
        color: (
          isOfBrackets: isOfBrackets,
          isActive: isActive,
          level: colorLevel,
        ),
      ));
    }
    return result;
  }

  /// The colors that were asked of the theme for the guides painted so far.
  final Map<GuideColor, Paint?> _colors = {};

  static const _indentColors = [
    (kEditorIndentGuide1, kEditorActiveIndentGuide1),
    (kEditorIndentGuide2, kEditorActiveIndentGuide2),
    (kEditorIndentGuide3, kEditorActiveIndentGuide3),
    (kEditorIndentGuide4, kEditorActiveIndentGuide4),
    (kEditorIndentGuide5, kEditorActiveIndentGuide5),
    (kEditorIndentGuide6, kEditorActiveIndentGuide6),
  ];

  static const _bracketColors = [
    (
      kEditorBracketPairGuideBackground1,
      kEditorBracketPairGuideActiveBackground1,
      kEditorBracketHighlightingForeground1,
    ),
    (
      kEditorBracketPairGuideBackground2,
      kEditorBracketPairGuideActiveBackground2,
      kEditorBracketHighlightingForeground2,
    ),
    (
      kEditorBracketPairGuideBackground3,
      kEditorBracketPairGuideActiveBackground3,
      kEditorBracketHighlightingForeground3,
    ),
    (
      kEditorBracketPairGuideBackground4,
      kEditorBracketPairGuideActiveBackground4,
      kEditorBracketHighlightingForeground4,
    ),
    (
      kEditorBracketPairGuideBackground5,
      kEditorBracketPairGuideActiveBackground5,
      kEditorBracketHighlightingForeground5,
    ),
    (
      kEditorBracketPairGuideBackground6,
      kEditorBracketPairGuideActiveBackground6,
      kEditorBracketHighlightingForeground6,
    ),
  ];

  /// Null if the theme has no color for these guides, or only invisible ones.
  Paint? _findColor(GuideColor guide) {
    EditorColor? visible(EditorColor? color) =>
        color == null || color.isTransparent ? null : color;
    EditorColor? find(ThemeColor id) => visible(context.theme.getColor(id));

    final all = guide.isOfBrackets
        ? [
            for (final (color, active, bracket) in _bracketColors)
              (
                find(color) ??
                    visible(context.theme.getColor(bracket)?.fade(0.3)),
                find(active) ?? find(bracket),
              ),
          ]
        : [
            for (final (color, active) in _indentColors)
              (find(color), find(active)),
          ];
    // A level whose color or active color is missing does not count.
    final colors = [
      for (final it in all)
        if (it case (final color?, final active?)) (color, active),
    ];
    if (colors.isEmpty) {
      return null;
    }
    final (color, active) = colors[guide.level % colors.length];
    return Paint()..color = (guide.isActive ? active : color).toUi();
  }

  /// The lines from the top to the bottom that can go on in the next line of the text,
  /// by their left side. Of two at the same place the later one is in front.
  final Map<double, (Rect, Paint)> _open = {};

  @override
  void paint(Canvas canvas, Size size) {
    _hadGuides = _guides.isNotEmpty;
    if (!_hadGuides) {
      return;
    }
    super.paint(canvas, size);
    for (final (box, paint) in _open.values) {
      canvas.drawRect(box, paint);
    }
    _open.clear();
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final thickness = snapLine(1);
    for (final (:left, :width, :side, :color)
        in _guides[lineNumber] ?? const <PlacedGuide>[]) {
      final paint = _colors.putIfAbsent(color, () => _findColor(color));
      if (paint == null) {
        continue;
      }
      final place = snap(
        Rect.fromLTRB(
          box.left + left,
          box.top,
          box.left + left + width,
          box.bottom,
        ),
      );
      if (side != null) {
        // It lies in front of the line from the top that begins at the same place.
        if (_open.remove(place.left) case (final box, final its)) {
          canvas.drawRect(box, its);
        }
      }
      switch (side) {
        case .top:
          canvas.drawRect(
            Rect.fromLTWH(place.left, place.top, place.width, thickness),
            paint,
          );
        case .bottom:
          canvas.drawRect(
            Rect.fromLTRB(
              place.left,
              place.bottom - thickness,
              place.right,
              place.bottom,
            ),
            paint,
          );
        case null:
          // One line for all lines of the text that it goes through.
          final line = Rect.fromLTWH(
            place.left,
            place.top,
            thickness,
            place.height,
          );
          switch (_open[line.left]) {
            case (final above, final its)
                when above.bottom == line.top && its.color == paint.color:
              _open[line.left] = (above.expandToInclude(line), paint);
            case final other:
              if (other case (final box, final its)) {
                canvas.drawRect(box, its);
              }
              _open[line.left] = (line, paint);
          }
      }
    }
  }
}
