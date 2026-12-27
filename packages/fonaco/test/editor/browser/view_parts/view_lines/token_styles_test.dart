@TestOn('vm')
library;

import 'dart:ui';

import 'package:donaco/view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/line_text.dart';
import 'package:fonaco/src/editor/browser/view_parts/view_lines/token_styles.dart';

import '../../../../../../donaco/test/platform/theme/test/common/test_theme_service.dart';

void main() {
  final styles = TokenStyles(
    EditorTheme(
      TestColorTheme(const {
        'editor.foreground': '#010101',
        'editorWhitespace.foreground': '#020202',
        'button.foreground': '#030303',
        'button.background': '#040404',
        'editor.selectionForeground': '#050505',
        'editor.compositionBorder': '#060606',
      }),
    ),
    colorMap: [
      for (final color in ['#000000', '#111111', '#222222']) .fromHex(color),
    ],
  );

  test('has the look of each class of the renderer', () {
    expect(styles.defaultStyle, const PartStyle(color: Color(0xFF010101)));
    const looks = {
      'mtki': PartStyle(isItalic: true),
      'mtkb': PartStyle(isBold: true),
      'mtku': PartStyle(isUnderlined: true),
      'mtks': PartStyle(isStruckThrough: true),
      'mtkw': PartStyle(color: Color(0xFF020202), isImportant: true),
      'mtkz': PartStyle(color: Color(0xFF020202), isImportant: true),
      'mtkcontrol': PartStyle(
        color: Color(0xFFFFFFFF),
        background: Color(0xFF960000),
        isImportant: true,
      ),
      'mtkoverflow': PartStyle(
        color: Color(0xFF030303),
        background: Color(0xFF040404),
        border: Color(0xFF030303),
      ),
      'inline-selected-text': PartStyle(color: Color(0xFF050505)),
      kCompositionClassName: PartStyle(
        isUnderlined: true,
        underlineColor: Color(0xFF060606),
      ),
      kChosenCompositionClassName: PartStyle(
        isUnderlined: true,
        underlineColor: Color(0xFF060606),
        isUnderlineThick: true,
      ),
    };
    for (final MapEntry(key: className, value: look) in looks.entries) {
      expect(styles[className], look, reason: className);
    }
  });

  test('leaves the color when that of a selected text cannot be seen', () {
    final styles = TokenStyles(
      EditorTheme(
        TestColorTheme(const {'editor.selectionForeground': '#05050500'}),
      ),
      colorMap: null,
    );
    expect(styles['inline-selected-text'], const PartStyle());
  });

  test('has the color of a token, or none for one that is not known', () {
    expect(styles['mtk1'], const PartStyle(color: Color(0xFF111111)));
    expect(styles['mtk2'], const PartStyle(color: Color(0xFF222222)));
    expect(styles['mtk12'], const PartStyle());
  });

  test('knows no other class', () {
    for (final className in ['mtkx', 'mtk', 'bracket', '']) {
      expect(styles[className], isNull, reason: className);
    }
  });
}
