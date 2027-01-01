import 'dart:ui';

import 'package:donaco/donaco.dart';

import '../../../../platform/colors.dart';
import '../../view_parts/decorations/decoration_style.dart';

/// The look of the boxes that the contributions of an editor show in the text, by
/// their class. Upstream has CSS for that beside a contribution.
DecorationStyle? contributedBoxStyle(String className, IColorTheme theme) =>
    switch (className) {
      'bracket-match' => _frame(
        theme,
        background: kEditorBracketMatchBackground,
        border: kEditorBracketMatchBorder,
      ),
      // Its range is empty.
      'selection-anchor' => const DecorationStyle(
        background: Color(0xff007acc),
        width: 2,
      ),
      'findMatch' => _frame(
        theme,
        background: kEditorFindMatchHighlight,
        border: kEditorFindMatchHighlightBorder,
        styleInHighContrast: .dotted,
      ),
      'currentFindMatch' => _frame(
        theme,
        background: kEditorFindMatch,
        border: kEditorFindMatchBorder,
        borderWidth: 2,
      ),
      'findScope' => _frame(
        theme,
        background: kEditorFindRangeHighlight,
        border: kEditorFindRangeHighlightBorder,
        styleInHighContrast: .dashed,
        hasLinesOutside: true,
      ),
      'rangeHighlight' => _frame(
        theme,
        background: kEditorRangeHighlight,
        border: kEditorRangeHighlightBorder,
        styleInHighContrast: .dotted,
      ),
      'selectionHighlight' => _frame(
        theme,
        background: kEditorSelectionHighlight,
        border: kEditorSelectionHighlightBorder,
        styleInHighContrast: .dotted,
        withoutFocus: DecorationStyle(
          background: theme
              .getColor(kEditorSelectionHighlight)
              ?.fade(0.5)
              .toUi(),
        ),
      ),
      'wordHighlight' => _frame(
        theme,
        background: kEditorWordHighlightBackground,
        border: kEditorWordHighlightBorder,
        styleInHighContrast: .dotted,
      ),
      'wordHighlightStrong' => _frame(
        theme,
        background: kEditorWordHighlightStrongBackground,
        border: kEditorWordHighlightStrongBorder,
        styleInHighContrast: .dotted,
      ),
      'wordHighlightText' => _frame(
        theme,
        background: kEditorWordHighlightTextBackground,
        border: kEditorWordHighlightTextBorder,
        styleInHighContrast: .dotted,
      ),
      _ => null,
    };

DecorationStyle _frame(
  IColorTheme theme, {
  required ThemeColor background,
  required ThemeColor border,
  double borderWidth = 1,
  DecorationLineStyle styleInHighContrast = .solid,
  bool hasLinesOutside = false,
  DecorationStyle? withoutFocus,
}) {
  final line = switch (theme.getColor(border)) {
    final color? => DecorationLine(
      color.toUi(),
      width: borderWidth,
      style: theme.type.isHighContrast ? styleInHighContrast : .solid,
    ),
    null => null,
  };
  return DecorationStyle(
    background: theme.getColor(background)?.toUi(),
    left: line,
    top: line,
    right: line,
    bottom: line,
    hasLinesOutside: hasLinesOutside,
    withoutFocus: withoutFocus,
  );
}
