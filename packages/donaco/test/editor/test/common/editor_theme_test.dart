import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/editor/common/editor_theme.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:donaco/src/platform/theme/common/theme_service.dart';
import 'package:test/test.dart';

class const _Theme(
  @override final EditorColorScheme type,
  final EditorColor _color,
) implements IColorTheme {
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      color == const ThemeColor('known') && useDefault ? _color : null;

  @override
  bool defines(ThemeColor color) => false;
}

void main() {
  test('the parts of a view see the theme that is set now', () {
    final light = _Theme(.light, .white);
    final dark = _Theme(.dark, .black);
    final theme = EditorTheme(light);
    expect(theme.type, EditorColorScheme.light);
    expect(theme.getColor(const ThemeColor('known')), EditorColor.white);
    theme.value = dark;
    expect(theme.type, EditorColorScheme.dark);
    expect(theme.getColor(const ThemeColor('known')), EditorColor.black);
    expect(theme.getColor(const ThemeColor('other')), null);
  });
}
