// Upstream: src/vs/platform/theme/test/common/testThemeService.ts
import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/base/common/themables.dart';
import 'package:donaco/src/platform/theme/common/color_utils.dart';
import 'package:donaco/src/platform/theme/common/theme.dart';
import 'package:donaco/src/platform/theme/common/theme_service.dart';

class TestColorTheme([
  final Map<String, String> _colors = const {},
  @override final EditorColorScheme type = .dark,
]) implements IColorTheme {
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      switch (_colors[color.id]) {
        final value? => .fromHex(value),
        null => null,
      };

  @override
  bool defines(ThemeColor color) => _colors.containsKey(color.id);
}

/// A theme that sets no color itself. Not in upstream.
class DefaultColorTheme(
  final ColorRegistry _registry, [
  @override final EditorColorScheme type = .dark,
]) implements IColorTheme {
  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      useDefault ? _registry.resolveDefaultColor(color, this) : null;

  @override
  bool defines(ThemeColor color) => false;
}
