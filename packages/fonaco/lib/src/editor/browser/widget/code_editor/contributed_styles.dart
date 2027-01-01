import 'dart:ui';

import 'package:donaco/donaco.dart';

import '../../../../platform/colors.dart';
import '../../view_parts/decorations/decoration_style.dart';
import '../../view_parts/view_lines/line_text.dart' show PartStyle;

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
      'folded-background' => DecorationStyle(
        background: theme.getColor(kEditorFoldBackground)?.toUi(),
      ),
      'codicon-folding-expanded' ||
      'codicon-folding-manual-expanded' => _arrow(theme, isCollapsed: false),
      'codicon-folding-collapsed' ||
      'codicon-folding-manual-collapsed' => _arrow(theme, isCollapsed: true),
      'alwaysShowFoldIcons' => const DecorationStyle(showsArrowAlways: true),
      // A placeholder can be empty.
      'snippet-placeholder' => _outlined(
        theme,
        background: kSnippetTabstopHighlightBackground,
        border: kSnippetTabstopHighlightBorder,
        minWidth: 2,
      ),
      'finish-snippet-placeholder' => _outlined(
        theme,
        background: kSnippetFinalTabstopHighlightBackground,
        border: kSnippetFinalTabstopHighlightBorder,
      ),
      _ => null,
    };

/// The look of what the contributions of an editor show between the characters, by its
/// class.
PartStyle? contributedTextStyle(String className, IColorTheme theme) =>
    switch (className) {
      // What stands for the lines that are folded away.
      'inline-folded' => PartStyle(
        color: theme.getColor(kEditorFoldPlaceholderForeground)?.toUi(),
        placeholder: const (text: '\u22EF', margin: 0.2),
      ),
      _ => null,
    };

DecorationStyle _arrow(IColorTheme theme, {required bool isCollapsed}) =>
    DecorationStyle(
      arrow: FoldingArrow(
        isCollapsed: isCollapsed,
        color: theme.getColor(kEditorGutterFoldingControlForeground)?.toUi(),
      ),
      showsArrowAlways: isCollapsed,
    );

DecorationStyle _outlined(
  IColorTheme theme, {
  required ThemeColor background,
  required ThemeColor border,
  double minWidth = 0,
}) => DecorationStyle(
  background: theme.getColor(background)?.toUi(),
  outline: switch (theme.getColor(border)) {
    final color? => DecorationLine(color.toUi()),
    null => null,
  },
  minWidth: minWidth,
);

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
