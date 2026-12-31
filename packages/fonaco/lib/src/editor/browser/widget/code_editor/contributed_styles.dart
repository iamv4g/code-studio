import 'dart:ui';

import 'package:donaco/donaco.dart';

import '../../../../platform/colors.dart';
import '../../view_parts/decorations/decoration_style.dart';

/// The look of the boxes that the contributions of an editor show in the text, by
/// their class. Upstream has CSS for that beside a contribution.
DecorationStyle? contributedBoxStyle(String className, IColorTheme theme) =>
    switch (className) {
      'bracket-match' => _frame(
        background: theme.getColor(kEditorBracketMatchBackground)?.toUi(),
        border: theme.getColor(kEditorBracketMatchBorder)?.toUi(),
      ),
      // Its range is empty.
      'selection-anchor' => const DecorationStyle(
        background: Color(0xff007acc),
        width: 2,
      ),
      _ => null,
    };

DecorationStyle _frame({Color? background, Color? border}) {
  final line = border == null ? null : DecorationLine(border);
  return DecorationStyle(
    background: background,
    left: line,
    top: line,
    right: line,
    bottom: line,
  );
}
