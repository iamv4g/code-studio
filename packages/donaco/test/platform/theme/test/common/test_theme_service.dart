// Upstream: src/vs/platform/theme/test/common/testThemeService.ts
import 'package:donaco/src/base/common/color.dart';
import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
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
        null || '' => null,
        final value => .fromHex(value),
      };

  @override
  bool defines(ThemeColor color) => _colors.containsKey(color.id);
}

/// A theme with some [colors] of its own and the defaults of [registry]. Not in
/// upstream.
class DefaultColorTheme(
  final ColorRegistry _registry, [
  EditorColorScheme type = .dark,
  Map<String, String> colors = const {},
]) extends TestColorTheme {
  this : super(colors, type);

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      super.getColor(color) ??
      (useDefault ? _registry.resolveDefaultColor(color, this) : null);
}

class TestThemeService([var IColorTheme? _theme])
    extends Disposable
    implements IThemeService {
  @override
  IColorTheme get colorTheme => _theme ??= TestColorTheme();

  late final _onDidColorThemeChange = registerDisposable(
    Emitter<IColorTheme>(),
  );
  @override
  Event<IColorTheme> get onDidColorThemeChange => _onDidColorThemeChange.event;

  void setTheme(IColorTheme theme) =>
      _onDidColorThemeChange.fire(_theme = theme);
}
