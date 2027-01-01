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
      ('selectionHighlight', Color(0x991D3B5A)),
      ('wordHighlight', Color(0xB8575757)),
      ('wordHighlightStrong', Color(0xB8004972)),
      ('wordHighlightText', Color(0xB8575757)),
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

  test('the placeholders of a snippet', () {
    // snippetSession.css, with the colors of editorColors.ts
    for (final (scheme, background, line) in const [
      (EditorColorScheme.dark, 0x4D7C7C7C, 0xFF525252),
      (EditorColorScheme.light, 0x330A3264, 0x800A3264),
      (EditorColorScheme.highContrastDark, 0x4D7C7C7C, 0xFF525252),
      (EditorColorScheme.highContrastLight, 0x330A3264, 0xFF292929),
    ]) {
      final place = styleOf('snippet-placeholder', scheme)!;
      expect(place.background?.toARGB32(), background, reason: '$scheme');
      expect(place.outline, isNull);
      expect(place.minWidth, 2);
      final last = styleOf('finish-snippet-placeholder', scheme)!;
      expect(last.background, isNull);
      expect(last.outline?.color.toARGB32(), line, reason: '$scheme');
      expect(last.outline?.width, 1);
      expect(last.minWidth, 0);
    }
  });

  test('has a frame in high contrast', () {
    for (final (className, width, lineStyle, isOutside) in const [
      ('findMatch', 1.0, DecorationLineStyle.dotted, false),
      ('currentFindMatch', 2.0, DecorationLineStyle.solid, false),
      ('findScope', 1.0, DecorationLineStyle.dashed, true),
      ('rangeHighlight', 1.0, DecorationLineStyle.dotted, false),
      ('selectionHighlight', 1.0, DecorationLineStyle.dotted, false),
      ('wordHighlight', 1.0, DecorationLineStyle.dotted, false),
      ('wordHighlightStrong', 1.0, DecorationLineStyle.dotted, false),
      ('wordHighlightText', 1.0, DecorationLineStyle.dotted, false),
    ]) {
      final style = styleOf(className, .highContrastDark)!;
      final line = style.left!;
      expect(line.width, width, reason: className);
      expect(line.style, lineStyle, reason: className);
      expect([style.top, style.right, style.bottom], everyElement(line));
      expect(style.hasLinesOutside, isOutside, reason: className);
    }
  });

  test('the same text as in the selection is half as strong without the '
      'focus', () {
    for (final type in const <EditorColorScheme>[.dark, .highContrastDark]) {
      final style = styleOf('selectionHighlight', type)!;
      final withoutFocus = style.withoutFocus!;
      expect(
        withoutFocus.background?.a,
        style.background == null
            ? isNull
            : closeTo(style.background!.a / 2, 0.01),
      );
      expect(withoutFocus.left, isNull);
      expect(styleOf('wordHighlight', type)!.withoutFocus, isNull);
    }
  });

  test('the signs of folding have the colors of the theme', () {
    for (final (className, isCollapsed, isAlways) in const [
      ('codicon-folding-expanded', false, false),
      ('codicon-folding-manual-expanded', false, false),
      ('codicon-folding-collapsed', true, true),
      ('codicon-folding-manual-collapsed', true, true),
    ]) {
      final style = styleOf(className, .dark)!;
      expect(style.arrow!.isCollapsed, isCollapsed, reason: className);
      expect(style.arrow!.color?.toARGB32(), 0xFFC5C5C5, reason: className);
      expect(style.showsArrowAlways, isAlways, reason: className);
    }
    final always = styleOf('alwaysShowFoldIcons', .dark)!;
    final merged = always.merge(styleOf('codicon-folding-expanded', .dark)!);
    expect(merged.arrow!.isCollapsed, isFalse);
    expect(merged.showsArrowAlways, isTrue);
    expect(
      styleOf('folded-background', .dark)!.background!.a,
      closeTo(0.3, 0.01),
    );

    final theme = DefaultColorTheme(colorRegistry, .dark);
    final dots = contributedTextStyle('inline-folded', theme)!;
    expect(dots.color?.toARGB32(), 0xFF808080);
    expect(dots.placeholder, (text: '\u22EF', margin: 0.2));
    expect(contributedTextStyle('other', theme), isNull);
  });
}
