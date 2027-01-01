@TestOn('vm')
library;

import 'package:donaco/donaco.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/decorations/decoration_style.dart';
import 'package:fonaco/src/editor/browser/widget/code_editor/contributed_styles.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';

void main() {
  DecorationStyle? styleOf(String className, EditorColorScheme type) =>
      contributedBoxStyle(className, DefaultColorTheme(colorRegistry, type));

  test('what was found has a color behind it', () {
    for (final (className, background) in const [
      ('findMatch', Color(0x55EA5C00)),
      ('currentFindMatch', Color(0xFF515C6A)),
      ('findScope', Color(0x663A3D41)),
      ('rangeHighlight', Color(0x0BFFFFFF)),
    ]) {
      final style = styleOf(className, .dark)!;
      expect(
        style.background?.toARGB32(),
        background.toARGB32(),
        reason: className,
      );
      expect(style.left, isNull, reason: className);
    }
    expect(styleOf('other', .dark), isNull);
  });

  test('the anchor of a selection is a line', () {
    // background-color and width in anchorSelect.css
    final style = styleOf('selection-anchor', .dark)!;
    expect(style.background?.toARGB32(), 0xff007acc);
    expect(style.width, 2);
  });

  test('has a frame in high contrast', () {
    for (final (className, width, lineStyle, isOutside) in const [
      ('findMatch', 1.0, DecorationLineStyle.dotted, false),
      ('currentFindMatch', 2.0, DecorationLineStyle.solid, false),
      ('findScope', 1.0, DecorationLineStyle.dashed, true),
      ('rangeHighlight', 1.0, DecorationLineStyle.dotted, false),
    ]) {
      final style = styleOf(className, .highContrastDark)!;
      final line = style.left!;
      expect(line.width, width, reason: className);
      expect(line.style, lineStyle, reason: className);
      expect([style.top, style.right, style.bottom], everyElement(line));
      expect(style.hasLinesOutside, isOutside, reason: className);
    }
  });
}
