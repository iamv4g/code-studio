import 'dart:ui';

import '../../view_parts/decorations/decoration_style.dart';

/// The look of the boxes that the contributions of an editor show in the text, by
/// their class. Upstream has a file with CSS beside each contribution.
DecorationStyle? contributedBoxStyle(String className) => switch (className) {
  // Its range is empty.
  'selection-anchor' => const DecorationStyle(
    background: Color(0xff007acc),
    width: 2,
  ),
  _ => null,
};
